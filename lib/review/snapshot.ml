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
    review =
      (match Store.Reviews.find tx rid with
      | Some r -> r
      | None -> Error.fail (Review_not_found rid));
    patchsets = Store.Patchsets.all tx rid;
    threads = Store.Threads.all tx rid;
    comments = Store.Comments.all tx rid;
    states = Store.State_changes.all tx rid;
    batches = Store.Batches.all tx rid;
  }

let read session rid =
  Store.read (Context.store session) (fun tx -> read_in tx rid)

let current path (r : Line_range.t) : anchor =
  `Current { path; line_start = r.first; line_end = r.last }

let anchors session patchsets =
  let latest =
    match List.rev patchsets with
    | r :: _ -> r
    | [] -> failwith "a review has at least one patchset"
  in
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
  let renames =
    memo (fun (from, to_) -> Git.renames (Context.repo session) ~from ~to_)
  in
  let hunks =
    memo (fun (from, to_, from_path, to_path) ->
        Git.diff_hunks (Context.repo session) ~from ~to_ ~from_path ~to_path)
  in
  fun ~patchset ~side ~path lines ->
    let from =
      side_oid side
        (List.find
           (fun (r : patchset) -> Patchset_no.equal r.n patchset)
           patchsets)
    in
    let to_ = side_oid side latest in
    if Oid.equal from to_ then current path lines
    else if not (Git.commit_exists (Context.repo session) from) then `Outdated
    else
      let to_path =
        Option.value ~default:path (List.assoc_opt path (renames (from, to_)))
      in
      match Line_map.follow (hunks (from, to_, path, to_path)) lines with
      | Some r -> current to_path r
      | None -> `Outdated

let states_of (s : t) thread =
  List.filter
    (fun (st : Store.State_changes.row) -> Thread_no.equal st.thread thread)
    s.states

let thread_states (s : t) =
  List.map
    (fun (t : Store.Threads.row) -> Views.thread_state (states_of s t.n))
    s.threads

let thread_views session (s : t) =
  let rid = s.review.id in
  let valid_transitions from =
    Rules.valid_thread_transitions ~review:s.review (Context.actor session).name
      ~from
  in
  let anchor = anchors session s.patchsets in
  List.map
    (fun (t : Store.Threads.row) ->
      let anchor =
        anchor ~patchset:t.patchset ~side:t.side ~path:t.path
          { first = t.first; last = t.last }
      in
      Views.thread ~review:rid ~anchor ~valid_transitions
        (List.filter
           (fun (c : Store.Comments.row) -> Thread_no.equal c.thread t.n)
           s.comments)
        (states_of s t.n) t)
    s.threads

let batch_views (s : t) =
  List.map
    (fun (b : Store.Batches.row) ->
      Views.batch ~threads:(Views.thread_changes s.comments s.states b.n) b)
    s.batches

let review_view session rid =
  let row = Stored_review.find session rid in
  let s = read session rid in
  Views.review row s.patchsets (thread_states s)
