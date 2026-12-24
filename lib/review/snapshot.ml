open Model
open Storage
open Types

let side_oid (side : Side.t) (patchset : patchset) =
  match side with `Old -> patchset.base | `New -> patchset.head

type t = {
  review : Store.Reviews.row;
  patchsets : patchset list;
  threads : Store.Threads.row list;
  comments : Store.Comments.row list;
  states : Store.State_changes.row list;
  batches : Store.Batches.row list;
}

let read_in tx rid =
  {
    review = Store.Reviews.find tx rid |> Error.or_fail (Review_not_found rid);
    patchsets = Store.Patchsets.all tx rid;
    threads = Store.Threads.all tx rid;
    comments = Store.Comments.all tx rid;
    states = Store.State_changes.all tx rid;
    batches = Store.Batches.all tx rid;
  }

let read cx rid = Context.read cx (fun tx -> read_in tx rid)

let lines_at path (r : Line_range.t) : current_lines =
  { path; line_start = r.first; line_end = r.last }

let anchors cx patchsets =
  let repo = Context.repo cx in
  let latest = Patchset.latest patchsets in
  let memo f =
    let table = Hashtbl.create 8 in
    fun key ->
      match Hashtbl.find_opt table key with
      | Some v -> v
      | None ->
          let v = f key in
          Hashtbl.add table key v;
          v
  in
  let renames = memo (fun (from, to_) -> Git.renames repo ~from ~to_) in
  let hunks =
    memo @@ fun (from, to_, from_path, to_path) ->
    Git.diff_hunks repo ~from ~to_ ~from_path ~to_path
  in
  fun ~patchset ~side ~path lines ->
    let from = patchsets |> Patchset.find patchset |> side_oid side in
    let to_ = side_oid side latest in
    if Oid.equal from to_ then `Current (lines_at path lines)
    else if not (Git.commit_exists repo from) then `Outdated
    else
      let to_path =
        renames (from, to_) |> List.assoc_opt path |> Option.value ~default:path
      in
      match Line_map.follow (hunks (from, to_, path, to_path)) lines with
      | Unchanged r -> `Current (lines_at to_path r)
      | Modified r -> `Modified (lines_at to_path r)
      | Deleted -> `Outdated

let thread_states (s : t) =
  s.threads
  |> List.map @@ fun (t : Store.Threads.row) ->
     s.states |> Store.State_changes.in_thread t.n |> Views.thread_state

let thread_views cx (s : t) =
  let rid = s.review.id in
  let valid_transitions from =
    Rules.valid_thread_transitions ~review:s.review (Context.actor_name cx)
      ~from
  in
  let anchor = anchors cx s.patchsets in
  s.threads
  |> List.map @@ fun (t : Store.Threads.row) ->
     let anchor =
       anchor ~patchset:t.patchset ~side:t.side ~path:t.path
         { first = t.first; last = t.last }
     in
     let comments = s.comments |> Store.Comments.in_thread t.n in
     let states = s.states |> Store.State_changes.in_thread t.n in
     Views.thread ~review:rid ~anchor ~valid_transitions comments states t

let batch_views (s : t) =
  s.batches
  |> List.map @@ fun (b : Store.Batches.row) ->
     Views.batch ~threads:(Views.thread_changes s.comments s.states b.n) b

let review_view cx rid =
  let row = Stored_review.find cx rid in
  let s = read cx rid in
  Views.review row s.patchsets (thread_states s)
