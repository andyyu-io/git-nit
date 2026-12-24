open Model
open Storage
open Types

let request session ?head ~title ~body ~base () =
  let branch =
    match head with
    | Some b -> b
    | None -> Git.current_branch (Context.repo session)
  in
  let head =
    match Git.resolve_branch (Context.repo session) branch with
    | Some h -> h
    | None -> Error.fail (Branch_not_found branch)
  in
  let fork = Git.merge_base (Context.repo session) ~base head in
  let now = Time.now () in
  let rid =
    Context.act session (fun tx ->
        Option.iter
          (fun existing -> Error.fail (Open_review_exists (branch, existing)))
          (Store.Reviews.live_on_branch tx branch);
        let rid =
          Store.Reviews.insert tx ~title ~body
            ~author:(Context.actor session).name ~branch ~base ~created_at:now
        in
        let first : patchset =
          { n = Patchset_no.of_int 1; base = fork; head; seen_at = now }
        in
        Store.Patchsets.insert tx rid first;
        Store.Events.insert tx rid (Patchset_published first.n)
          ~author:(Context.actor session).name ~occurred_at:now;
        rid)
  in
  Log.info (fun m ->
      m "requested a review"
        ~tags:
          Logs.Tag.(
            Context.done_to rid session
            |> add Log.branch branch |> add Log.base base |> add Log.head head));
  Snapshot.review_view session rid

let list session state =
  List.map
    (fun (row : Store.Reviews.row) ->
      ignore (Stored_review.sync session row);
      let s = Snapshot.read session row.id in
      Views.summary row s.patchsets (Snapshot.thread_states s))
    (Store.read (Context.store session) (fun tx -> Store.Reviews.list tx state))

let show session rid =
  let row = Stored_review.synced session rid in
  let s = Snapshot.read session rid in
  Views.detail
    ~verdicts:(Rules.verdicts ~review:row (Context.actor session).name)
    ~valid_transitions:(Rules.valid_review_transitions row)
    row s.patchsets
    (Snapshot.thread_views session s)
    (Snapshot.batch_views s)

let thread session rid tn =
  ignore (Stored_review.synced session rid);
  match
    List.find_opt
      (fun (t : thread) -> Thread_no.equal t.n tn)
      (Snapshot.thread_views session (Snapshot.read session rid))
  with
  | Some t -> t
  | None -> Error.fail (Thread_not_found (rid, tn))

let threads session rid state =
  ignore (Stored_review.synced session rid);
  let all = Snapshot.thread_views session (Snapshot.read session rid) in
  match state with
  | None -> all
  | Some st -> List.filter (fun (t : thread) -> t.state = st) all

let edit session rid ~body =
  let review = Stored_review.synced session rid in
  Rules.require_role As_author Edit_description ~review
    (Context.actor session).name;
  Rules.require_live review;
  Context.act session (fun tx -> Store.Reviews.set_body tx rid body);
  Log.info (fun m ->
      m "edited the description" ~tags:(Context.done_to rid session));
  Snapshot.review_view session rid

let close session rid =
  let review = Stored_review.synced session rid in
  Rules.require_live review;
  let at = Time.now () in
  Context.act session (fun tx ->
      Store.Reviews.close tx rid { by = Context.actor session; at };
      Store.Events.insert tx rid Review_closed
        ~author:(Context.actor session).name ~occurred_at:at);
  Log.info (fun m -> m "closed the review" ~tags:(Context.done_to rid session));
  Snapshot.review_view session rid

(* Viewed files *)

let viewed_in session rid : viewed_files =
  {
    review = rid;
    files =
      List.map Views.viewed_file
        (Store.read (Context.store session) (fun tx ->
             Store.Viewed_files.all tx rid ~viewer:(Context.actor session).name));
  }

let viewed session rid =
  ignore (Stored_review.find session rid);
  viewed_in session rid

let mark_viewed session rid (f : viewed_file) =
  ignore (Stored_review.find session rid);
  let viewed_at = Time.now () in
  Context.act session (fun tx ->
      Store.Viewed_files.set tx rid ~viewer:(Context.actor session).name
        { path = f.path; blobs = f.blobs; viewed_at });
  Log.debug (fun m ->
      m "marked a file viewed"
        ~tags:(Logs.Tag.add Log.path f.path (Context.done_to rid session)));
  viewed_in session rid

let unmark_viewed session rid path =
  ignore (Stored_review.find session rid);
  Context.act session (fun tx ->
      Store.Viewed_files.delete tx rid ~viewer:(Context.actor session).name path);
  Log.debug (fun m ->
      m "unmarked a viewed file"
        ~tags:(Logs.Tag.add Log.path path (Context.done_to rid session)));
  viewed_in session rid

let sync session =
  List.iter
    (fun row -> ignore (Stored_review.sync session row))
    (Store.read (Context.store session) (fun tx -> Store.Reviews.list tx None))
