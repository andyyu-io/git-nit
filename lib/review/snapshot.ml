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
  review_comments : review_comment list;
  verdicts : Verdict.t Published.allowed;
}

let read_in tx rid =
  let review =
    Store.Reviews.find tx rid |> Error.or_fail (Review_not_found rid)
  in
  let (module Source) = Sources.of_review review in
  let { threads; comments; states; batches; review_comments; verdicts } :
      Published.contents =
    Source.read tx review
  in
  {
    review;
    patchsets = Store.Patchsets.all tx rid;
    threads;
    comments;
    states;
    batches;
    review_comments;
    verdicts;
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
  (* A forge names a file as the head does, on either side. *)
  let old_paths =
    Fun.memo (module Oid) @@ fun head ->
    Git.renames repo ~from:(fork head) ~to_:head
    |> List.map (fun (old_path, new_path) -> (new_path, old_path))
  in
  let path_on (side : Side.t) (made_on : Published.made_on) path =
    match (made_on, side) with
    | Commit head, `Old ->
        old_paths head |> List.assoc_opt path |> Option.value ~default:path
    | Commit _, `New | Patchset _, (`Old | `New) -> path
  in
  fun ~made_on ~side ~path lines ->
    let to_ = side_oid side latest in
    match commented_on side made_on with
    | None -> `Outdated
    | Some from when Oid.equal from to_ ->
        `Current (lines_at (path_on side made_on path) lines)
    | Some from -> (
        let path = path_on side made_on path in
        let to_path, hunks = followed from to_ path in
        match Line_map.follow hunks lines with
        | Unchanged r -> `Current (lines_at to_path r)
        | Modified r -> `Modified (lines_at to_path r)
        | Deleted -> `Outdated)

let thread_states (s : t) =
  s.threads |> List.map (fun (t : Published.thread) -> t.state)

let allowed cx (review : Store.Reviews.row) allowed ~by_role =
  match ((allowed : _ Published.allowed), review.state) with
  | By_role, _ -> by_role ~review (Context.actor_name cx)
  | Only _, `Closed _ -> []
  | Only given, (`Open | `Approved) ->
      if Rules.may_write review (Context.actor cx) then given else []

let verdicts cx (s : t) = allowed cx s.review s.verdicts ~by_role:Rules.verdicts

let thread_views cx (s : t) =
  let rid = s.review.id in
  let valid_transitions (t : Published.thread) from =
    allowed cx s.review t.moves ~by_role:(Rules.valid_thread_transitions ~from)
  in
  let anchor = anchors cx s.review s.patchsets in
  s.threads
  |> List.map @@ fun (t : Published.thread) ->
     let anchor = anchor ~made_on:t.made_on ~side:t.side ~path:t.path t.lines in
     let comments = s.comments |> Store.Comments.in_thread t.n in
     Views.thread ~review:rid ~patchsets:s.patchsets ~anchor
       ~valid_transitions:(valid_transitions t) comments t

let batch_views cx (s : t) =
  s.batches
  |> List.map @@ fun (b : Published.batch) ->
     Views.batch ~viewer:(Context.actor_name cx) ~patchsets:s.patchsets
       ~threads:(Views.thread_changes s.comments s.states b.n)
       ~comment:(Store.Review_comments.in_batch b.n s.review_comments)
       b

let review_view cx rid =
  let s = read cx rid in
  Views.review s.review s.patchsets (thread_states s)
