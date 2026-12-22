open Model
open Storage
open Types

let comment (c : Store.Comments.row) : comment =
  {
    id = c.id;
    author = c.author;
    body = c.body;
    suggestion = c.suggestion;
    created_at = c.created_at;
  }

let thread ~review ~anchor ~valid_transitions comments states
    (t : Store.Threads.row) : thread =
  let latest : Store.State_changes.row option =
    List.nth_opt (List.rev states) 0
  in
  let state = match latest with Some s -> s.state | None -> `Open in
  {
    review;
    n = t.n;
    patchset = t.patchset;
    path = t.path;
    side = t.side;
    line_start = t.first;
    line_end = t.last;
    quoted = t.quoted;
    created_by = t.created_by;
    created_at = t.created_at;
    anchor;
    state;
    valid_transitions = valid_transitions state;
    addressed_in =
      (match latest with
      | Some ({ state = `Addressed; _ } as s) -> Some s.patchset
      | Some { state = `Open | `Resolved; _ } | None -> None);
    comments = List.map comment comments;
  }

let draft_entry ~anchor (e : Store.Drafts.row) : draft_entry =
  let action : draft_action =
    match e.action with
    | `Start_thread { thread = t; quoted } ->
        `Start_thread
          {
            path = t.path;
            side = t.side;
            line_start = t.lines.first;
            line_end = t.lines.last;
            quoted;
            body = t.body;
            suggestion = t.suggestion;
            anchor =
              anchor ~patchset:e.patchset ~side:t.side ~path:t.path t.lines;
          }
    | (`Reply _ | `Set_state _) as action -> action
  in
  { id = e.id; patchset = e.patchset; drafted_at = e.drafted_at; action }

let touched comments states (b : Batch_no.t) =
  let in_batch batch = Batch_no.equal batch b in
  List.filter_map
    (fun (c : Store.Comments.row) ->
      if in_batch c.batch then Some c.thread else None)
    comments
  @ List.filter_map
      (fun (s : Store.State_changes.row) ->
        if in_batch s.batch then Some s.thread else None)
      states
  |> List.sort_uniq Thread_no.compare

let batch ~touched (b : Store.Batches.row) : batch =
  {
    n = b.n;
    author = b.author;
    verdict = b.verdict;
    body = b.body;
    patchset = b.patchset;
    threads = touched;
    submitted_at = b.submitted_at;
  }

let latest_no patchsets =
  match List.rev patchsets with
  | (r : patchset) :: _ -> r.n
  | [] -> invalid_arg "a review has at least one patchset"

let count state threads =
  List.length (List.filter (fun (t : thread) -> t.state = state) threads)

let summary (row : Store.Reviews.row) patchsets threads : review_summary =
  {
    id = row.id;
    title = row.title;
    author = row.author;
    branch = row.branch;
    base = row.base;
    state = row.state;
    latest_patchset = latest_no patchsets;
    open_threads = count `Open threads;
    addressed_threads = count `Addressed threads;
  }

let review (row : Store.Reviews.row) patchsets threads : review =
  {
    id = row.id;
    title = row.title;
    author = row.author;
    branch = row.branch;
    base = row.base;
    state = row.state;
    latest_patchset = latest_no patchsets;
    open_threads = count `Open threads;
    addressed_threads = count `Addressed threads;
    body = row.body;
    patchsets;
  }

let detail ~verdicts ~valid_transitions (row : Store.Reviews.row) patchsets
    threads batches : review_detail =
  {
    id = row.id;
    title = row.title;
    author = row.author;
    branch = row.branch;
    base = row.base;
    state = row.state;
    latest_patchset = latest_no patchsets;
    open_threads = count `Open threads;
    addressed_threads = count `Addressed threads;
    body = row.body;
    patchsets;
    batches;
    threads;
    verdicts;
    valid_transitions;
  }

let viewed_file (r : Store.Viewed_files.row) : viewed_file =
  { path = r.path; blobs = r.blobs }

let closure (review : Store.Reviews.row) =
  match review.state with
  | `Closed c -> c
  | `Open | `Approved ->
      Format.kasprintf failwith "review %a has a closed event but is %a"
        Review_id.pp review.id Review_state.pp review.state

let event (review : Store.Reviews.row) patchsets threads batches
    (e : Store.Events.row) : event =
  let rid = review.id in
  match e.kind with
  | Patchset_published n ->
      let patchset =
        List.find (fun (r : patchset) -> Patchset_no.equal r.n n) patchsets
      in
      `Patchset ({ review = rid; patchset } : patchset_event)
  | Batch_published n ->
      let batch = List.find (fun (b : batch) -> Batch_no.equal b.n n) batches in
      let threads =
        List.filter
          (fun (t : thread) -> List.exists (Thread_no.equal t.n) batch.threads)
          threads
      in
      `Batch ({ review = rid; batch; threads } : batch_event)
  | Review_closed ->
      `Closed ({ review = rid; closed = closure review } : closed_event)
