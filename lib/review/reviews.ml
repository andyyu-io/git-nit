open Model
open Storage
open Types

let request cx ?head ~title ~body ~base () =
  let repo = Context.repo cx in
  let author = Context.actor_name cx in
  let branch =
    match head with Some b -> b | None -> Git.current_branch repo
  in
  let head =
    Git.resolve_branch repo branch |> Error.or_fail (Branch_not_found branch)
  in
  let fork = Git.merge_base repo ~base head in
  let now = Time.now () in
  let rid =
    Context.act cx @@ fun tx ->
    Store.Reviews.live_on_branch tx branch
    |> Option.iter (fun existing ->
        Error.fail (Open_review_exists (branch, existing)));
    let rid =
      Store.Reviews.insert tx ~title ~body ~author ~branch ~base ~created_at:now
    in
    let first : patchset =
      { n = Patchset_no.of_int 1; base = fork; head; seen_at = now }
    in
    Store.Patchsets.insert tx rid first;
    Store.Events.insert tx rid (Patchset_published first.n) ~author
      ~occurred_at:now;
    rid
  in
  Log.info (fun m ->
      m "requested a review"
        ~tags:
          Logs.Tag.(
            Context.done_to rid cx |> add Log.branch branch |> add Log.base base
            |> add Log.head head));
  Snapshot.review_view cx rid

let list cx state =
  Context.read cx (fun tx -> Store.Reviews.list tx state)
  |> List.map @@ fun (row : Store.Reviews.row) ->
     ignore (Stored_review.record_if_moved cx row);
     let s = Snapshot.read cx row.id in
     Views.summary row s.patchsets (Snapshot.thread_states s)

let show cx rid =
  let row = Stored_review.refresh cx rid in
  let s = Snapshot.read cx rid in
  Views.detail
    ~verdicts:(Rules.verdicts ~review:row (Context.actor_name cx))
    ~valid_transitions:(Rules.valid_review_transitions row)
    row s.patchsets
    (Snapshot.thread_views cx s)
    (Snapshot.batch_views s)

let thread cx rid tn =
  ignore (Stored_review.refresh cx rid : Store.Reviews.row);
  Snapshot.read cx rid |> Snapshot.thread_views cx
  |> List.find_opt (fun (t : thread) -> Thread_no.equal t.n tn)
  |> Error.or_fail (Thread_not_found (rid, tn))

let threads cx rid state =
  ignore (Stored_review.refresh cx rid : Store.Reviews.row);
  let all = Snapshot.read cx rid |> Snapshot.thread_views cx in
  match state with
  | None -> all
  | Some st -> all |> List.filter (fun (t : thread) -> t.state = st)

let edit cx rid ~body =
  let review = Stored_review.refresh cx rid in
  Rules.require_role As_author Edit_description ~review (Context.actor_name cx);
  Rules.require_live review;
  Context.act cx (fun tx -> Store.Reviews.set_body tx rid body);
  Log.info (fun m -> m "edited the description" ~tags:(Context.done_to rid cx));
  Snapshot.review_view cx rid

let close cx rid =
  let review = Stored_review.refresh cx rid in
  Rules.require_live review;
  let at = Time.now () in
  Context.act cx (fun tx ->
      Store.Reviews.close tx rid { by = Context.actor cx; at };
      Store.Events.insert tx rid Review_closed ~author:(Context.actor_name cx)
        ~occurred_at:at);
  Log.info (fun m -> m "closed the review" ~tags:(Context.done_to rid cx));
  Snapshot.review_view cx rid

(* Viewed files *)

let viewed_in cx rid : viewed_files =
  let files =
    Context.read cx @@ fun tx ->
    Store.Viewed_files.all tx rid ~viewer:(Context.actor_name cx)
  in
  { review = rid; files = List.map Views.viewed_file files }

let viewed cx rid =
  Stored_review.require cx rid;
  viewed_in cx rid

let mark_viewed cx rid (f : viewed_file) =
  Stored_review.require cx rid;
  let viewed_at = Time.now () in
  Context.act cx (fun tx ->
      Store.Viewed_files.set tx rid ~viewer:(Context.actor_name cx)
        { path = f.path; blobs = f.blobs; viewed_at });
  Log.debug (fun m ->
      m "marked a file viewed"
        ~tags:(Logs.Tag.add Log.path f.path (Context.done_to rid cx)));
  viewed_in cx rid

let unmark_viewed cx rid path =
  Stored_review.require cx rid;
  Context.act cx (fun tx ->
      Store.Viewed_files.delete tx rid ~viewer:(Context.actor_name cx) path);
  Log.debug (fun m ->
      m "unmarked a viewed file"
        ~tags:(Logs.Tag.add Log.path path (Context.done_to rid cx)));
  viewed_in cx rid

let sync cx =
  Context.read cx (fun tx -> Store.Reviews.list tx None)
  |> List.iter (fun row -> ignore (Stored_review.record_if_moved cx row))
