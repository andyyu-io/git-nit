open Model
open Storage
open Types

let side_oid (side : Side.t) (patchset : patchset) =
  match side with `Old -> patchset.base | `New -> patchset.head

type t = {
  review : Store.Reviews.row;
  patchsets : patchset list;
  threads : Published.thread list;
  comments : Store.Comments.row list;
  states : Store.State_changes.row list;
  batches : Published.batch list;
}

let read_in tx rid =
  let review =
    Store.Reviews.find tx rid |> Error.or_fail (Review_not_found rid)
  in
  let (module Source) = Sources.of_review review in
  let { threads; comments; states; batches } : Published.contents =
    Source.read tx review
  in
  {
    review;
    patchsets = Store.Patchsets.all tx rid;
    threads;
    comments;
    states;
    batches;
  }

let read cx rid = Context.read cx (fun tx -> read_in tx rid)

let lines_at path (r : Line_range.t) : current_lines =
  { path; line_start = r.first; line_end = r.last }

let anchors cx (review : Store.Reviews.row) patchsets =
  let repo = Context.repo cx in
  let latest = Patchset.latest patchsets in
  (* Each file's path and hunks between two commits, asking git once for the
     commits' renames and once for the file's hunks. *)
  let followed =
    Fun.memo (module Oid) @@ fun from ->
    Fun.memo (module Oid) @@ fun to_ ->
    let renames = Git.renames repo ~from ~to_ in
    Fun.memo (module Path) @@ fun path ->
    let to_path = List.assoc_opt path renames |> Option.value ~default:path in
    (to_path, Git.diff_hunks repo ~from ~to_ ~from_path:path ~to_path)
  in
  (* A side of the diff that lines were commented on, if git still has it. *)
  let existing =
    Fun.memo (module Oid) @@ fun oid ->
    if Git.commit_exists repo oid then Some oid else None
  in
  let fork =
    Fun.memo (module Oid)
    @@ Stored_review.fork cx ~base:review.base ~pull_request:review.pull_request
  in
  let commented_on (side : Side.t) (made_on : Published.made_on) =
    match (made_on, side) with
    | Patchset n, _ -> patchsets |> Patchset.find n |> side_oid side |> existing
    | Commit head, `New -> existing head
    | Commit head, `Old -> existing head |> Option.map fork
  in
  fun ~made_on ~side ~path lines ->
    let to_ = side_oid side latest in
    match commented_on side made_on with
    | None -> `Outdated
    | Some from when Oid.equal from to_ -> `Current (lines_at path lines)
    | Some from -> (
        let to_path, hunks = followed from to_ path in
        match Line_map.follow hunks lines with
        | Unchanged r -> `Current (lines_at to_path r)
        | Modified r -> `Modified (lines_at to_path r)
        | Deleted -> `Outdated)

let thread_states (s : t) =
  s.threads |> List.map (fun (t : Published.thread) -> t.state)

let thread_views cx (s : t) =
  let rid = s.review.id in
  let valid_transitions from =
    Rules.valid_thread_transitions ~review:s.review (Context.actor_name cx)
      ~from
  in
  let anchor = anchors cx s.review s.patchsets in
  s.threads
  |> List.map @@ fun (t : Published.thread) ->
     let anchor = anchor ~made_on:t.made_on ~side:t.side ~path:t.path t.lines in
     let comments = s.comments |> Store.Comments.in_thread t.n in
     Views.thread ~review:rid ~patchsets:s.patchsets ~anchor ~valid_transitions
       comments t

let batch_views (s : t) =
  s.batches
  |> List.map @@ fun (b : Published.batch) ->
     Views.batch ~patchsets:s.patchsets
       ~threads:(Views.thread_changes s.comments s.states b.n)
       b

let review_view cx rid =
  let s = read cx rid in
  Views.review s.review s.patchsets (thread_states s)
