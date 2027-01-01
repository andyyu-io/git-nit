open Model
open Storage
open Types

let request cx ?head ?base ~title ~body () =
  let repo = Context.repo cx in
  let author = Context.actor_name cx in
  let branch =
    match head with Some b -> b | None -> Git.current_branch repo
  in
  let head =
    Git.resolve_branch repo branch |> Error.or_fail (Branch_not_found branch)
  in
  let base =
    match base with Some b -> b | None -> Repository.default_base cx
  in
  Rules.require_other_base ~branch ~base;
  let fork = Git.merge_base repo ~base head in
  let now = Time.now () in
  let rid =
    Context.act cx @@ fun tx ->
    Store.Reviews.open_on_branch tx branch
    |> Option.iter (fun existing ->
        Error.fail (Open_review_exists (branch, existing)));
    let rid =
      Store.Reviews.insert tx ~title ~body ~author ~branch ~base ~created_at:now
    in
    let first : snapshot =
      {
        n = Snapshot_no.of_int 1;
        base_branch = base;
        base = fork;
        head;
        seen_at = now;
      }
    in
    Store.Snapshots.insert tx rid first;
    Store.Events.insert tx rid (Snapshot_published first.n) ~author
      ~occurred_at:now;
    rid
  in
  Log.info (fun m ->
      m "requested a review"
        (Context.done_to rid cx
           [ Log.branch branch; Log.base base; Log.head head ]));
  Published.review_view cx rid

let sync cx =
  Context.read cx (fun tx ->
      Store.Reviews.list tx ~state:`Open Review_order.default ~after:None
        ~limit:None)
  |> List.iter (fun row -> ignore (Stored_review.record_if_moved cx row : bool))

let cursor sort (row : Store.Reviews.row) : Review_cursor.t =
  let at =
    match (sort : Review_sort.t) with
    | Created -> row.created_at
    | Updated -> row.updated_at
  in
  { sort; at; id = row.id }

let require_same_sort ({ sort; direction = _ } : Review_order.t)
    (after : Review_cursor.t) =
  if after.sort <> sort then
    Format.kasprintf invalid_arg "a cursor by %s in a list by %s"
      (Review_sort.to_string after.sort)
      (Review_sort.to_string sort)

let summary cx (row : Store.Reviews.row) =
  let s = Published.read cx row.id in
  Views.summary row s.snapshots (Published.thread_states s)

let list cx ?state ?latest_verdict ?(order = Review_order.default) ?after ?limit
    () : review_page =
  Option.iter (require_same_sort order) after;
  sync cx;
  let rows =
    Context.read cx @@ fun tx ->
    Store.Reviews.list tx ?state ?latest_verdict order ~after
      ~limit:(Paging.with_one_more limit)
  in
  let page = Paging.first limit rows in
  {
    reviews = List.map (summary cx) page.items;
    next = Option.map (cursor order.sort) page.last;
  }

let counts cx = Context.read cx Store.Reviews.counts

let show cx rid =
  ignore (Stored_review.refresh cx rid : Store.Reviews.row);
  let s = Published.read cx rid in
  Views.detail
    ~verdicts:(Rules.verdicts ~review:s.review (Context.actor_name cx))
    ~valid_transitions:(Rules.valid_review_transitions s.review)
    s.review s.snapshots
    (Published.thread_views cx s)
    (Published.batch_views s) s.review_comments

let thread cx rid tn =
  ignore (Stored_review.refresh cx rid : Store.Reviews.row);
  Published.read cx rid |> Published.thread_views cx
  |> List.find_opt (fun (t : thread) -> Thread_no.equal t.n tn)
  |> Error.or_fail (Thread_not_found (rid, tn))

let threads cx rid state =
  ignore (Stored_review.refresh cx rid : Store.Reviews.row);
  let all = Published.read cx rid |> Published.thread_views cx in
  match state with
  | None -> all
  | Some st -> all |> List.filter (fun (t : thread) -> t.state = st)

(* Fails unless the review can compare with [base]: another branch, which
   shares history with the review's latest snapshot. *)
let require_base cx (review : Store.Reviews.row) base =
  Rules.require_other_base ~branch:review.branch ~base;
  let head = (Stored_review.latest_snapshot cx review.id).head in
  ignore (Git.merge_base (Context.repo cx) ~base head : Oid.t)

let edit cx ?title ?body ?base rid =
  let review = Stored_review.refresh cx rid in
  Rules.require_role As_author Edit_review ~review (Context.actor_name cx);
  Rules.require_open review;
  Option.iter (require_base cx review) base;
  Context.act cx (fun tx -> Store.Reviews.update tx ?title ?body ?base rid);
  Log.info (fun m -> m "edited the review" (Context.done_to rid cx []));
  ignore (Stored_review.refresh cx rid : Store.Reviews.row);
  Published.review_view cx rid

let comment cx rid ~body =
  let review = Stored_review.refresh cx rid in
  Rules.require_open review;
  let created_at = Time.now () in
  let comment =
    Context.act cx @@ fun tx ->
    let comment : review_comment =
      {
        n = Store.Review_comments.next_no tx rid;
        author = Context.actor cx;
        body;
        batch = None;
        created_at;
      }
    in
    Store.Review_comments.insert tx rid comment;
    Store.Events.insert tx rid (Review_comment_published comment.n)
      ~author:comment.author.name ~occurred_at:created_at;
    comment
  in
  Log.info (fun m ->
      m "commented on the review"
        (Context.done_to rid cx [ Log.review_comment comment.n ]));
  comment

let close cx rid outcome =
  let review = Stored_review.refresh cx rid in
  Rules.require_open review;
  let at = Time.now () in
  Context.act cx (fun tx ->
      Store.Reviews.close tx rid { outcome; by = Context.actor cx; at };
      Store.Events.insert tx rid Review_closed ~author:(Context.actor_name cx)
        ~occurred_at:at);
  Log.info (fun m ->
      m "closed the review" (Context.done_to rid cx [ Log.outcome outcome ]));
  Published.review_view cx rid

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
      m "marked a file viewed" (Context.done_to rid cx [ Log.path f.path ]));
  viewed_in cx rid

let unmark_viewed cx rid path =
  Stored_review.require cx rid;
  Context.act cx (fun tx ->
      Store.Viewed_files.delete tx rid ~viewer:(Context.actor_name cx) path);
  Log.debug (fun m ->
      m "unmarked a viewed file" (Context.done_to rid cx [ Log.path path ]));
  viewed_in cx rid
