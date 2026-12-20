open Types

let last_where p xs =
  List.fold_left (fun acc x -> if p x then Some x else acc) None xs

let comment (c : Store.Comments.row) : comment =
  {
    id = c.id;
    author = c.author;
    body = c.body;
    suggestion = c.suggestion;
    at = c.at;
    draft = Option.is_none c.batch;
  }

let thread ~viewer ~review ~outdated comments states (t : Store.Threads.row) :
    thread =
  let published =
    last_where
      (fun (s : Store.State_changes.row) -> Option.is_some s.batch)
      states
  in
  let pending =
    last_where
      (fun (s : Store.State_changes.row) ->
        Option.is_none s.batch && Author.equal s.author viewer)
      states
  in
  {
    review;
    n = t.n;
    revision = t.revision;
    path = t.path;
    side = t.side;
    start = t.first;
    end_ = t.last;
    quoted = t.quoted;
    outdated;
    state = (match published with Some s -> s.state | None -> `Open);
    pending_state =
      Option.map (fun (s : Store.State_changes.row) -> s.state) pending;
    addressed_in =
      (match published with
      | Some ({ state = `Addressed; _ } as s) -> Some s.revision
      | Some { state = `Open | `Resolved; _ } | None -> None);
    comments = List.map comment comments;
  }

let touched comments states (b : Batch_no.t) =
  let in_batch batch = Option.equal Batch_no.equal batch (Some b) in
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
    revision = b.revision;
    threads = touched;
    at = b.at;
  }

let latest_no revisions =
  match List.rev revisions with
  | (r : revision) :: _ -> r.n
  | [] -> invalid_arg "a review has at least one revision"

let count state threads =
  List.length (List.filter (fun (t : thread) -> t.state = state) threads)

let summary (row : Store.Reviews.row) revisions threads : review_summary =
  {
    id = row.id;
    title = row.title;
    author = row.author;
    branch = row.branch;
    base = row.base;
    state = row.state;
    latest_revision = latest_no revisions;
    open_threads = count `Open threads;
    addressed_threads = count `Addressed threads;
  }

let review (row : Store.Reviews.row) revisions threads : review =
  {
    id = row.id;
    title = row.title;
    author = row.author;
    branch = row.branch;
    base = row.base;
    state = row.state;
    latest_revision = latest_no revisions;
    open_threads = count `Open threads;
    addressed_threads = count `Addressed threads;
    body = row.body;
    revisions;
  }

let detail (row : Store.Reviews.row) revisions threads batches : review_detail =
  {
    id = row.id;
    title = row.title;
    author = row.author;
    branch = row.branch;
    base = row.base;
    state = row.state;
    latest_revision = latest_no revisions;
    open_threads = count `Open threads;
    addressed_threads = count `Addressed threads;
    body = row.body;
    revisions;
    batches;
    threads;
  }
