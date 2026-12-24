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

let latest_change states : Store.State_changes.row option =
  List.nth_opt (List.rev states) 0

let thread_state states : thread_state =
  match latest_change states with Some s -> s.state | None -> `Open

let thread ~review ~anchor ~valid_transitions comments states
    (t : Store.Threads.row) : thread =
  let state = thread_state states in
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
      (match latest_change states with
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

let thread_changes comments states (b : Batch_no.t) : thread_change list =
  let comments =
    comments
    |> List.filter (fun (c : Store.Comments.row) -> Batch_no.equal c.batch b)
  in
  let states =
    states
    |> List.filter (fun (s : Store.State_changes.row) ->
        Batch_no.equal s.batch b)
  in
  let change thread : thread_change =
    {
      thread;
      comments =
        comments
        |> List.filter (fun (c : Store.Comments.row) ->
            Thread_no.equal c.thread thread)
        |> List.map comment;
      state =
        List.rev states
        |> List.find_opt (fun (s : Store.State_changes.row) ->
            Thread_no.equal s.thread thread)
        |> Option.map (fun (s : Store.State_changes.row) -> s.state);
    }
  in
  List.map (fun (c : Store.Comments.row) -> c.thread) comments
  @ List.map (fun (s : Store.State_changes.row) -> s.thread) states
  |> List.sort_uniq Thread_no.compare
  |> List.map change

let batch ~threads (b : Store.Batches.row) : batch =
  {
    n = b.n;
    author = b.author;
    verdict = b.verdict;
    body = b.body;
    patchset = b.patchset;
    threads;
    submitted_at = b.submitted_at;
  }

let latest_no patchsets =
  match List.rev patchsets with
  | (r : patchset) :: _ -> r.n
  | [] -> invalid_arg "a review has at least one patchset"

let count (state : thread_state) states =
  states |> List.filter (fun s -> s = state) |> List.length

let summary (row : Store.Reviews.row) patchsets thread_states : review_summary =
  {
    id = row.id;
    title = row.title;
    author = row.author;
    branch = row.branch;
    base = row.base;
    state = row.state;
    latest_patchset = latest_no patchsets;
    open_threads = count `Open thread_states;
    addressed_threads = count `Addressed thread_states;
  }

let review (row : Store.Reviews.row) patchsets thread_states : review =
  {
    id = row.id;
    title = row.title;
    author = row.author;
    branch = row.branch;
    base = row.base;
    state = row.state;
    latest_patchset = latest_no patchsets;
    open_threads = count `Open thread_states;
    addressed_threads = count `Addressed thread_states;
    body = row.body;
    patchsets;
  }

let detail ~verdicts ~valid_transitions (row : Store.Reviews.row) patchsets
    threads batches : review_detail =
  let thread_states = List.map (fun (t : thread) -> t.state) threads in
  {
    id = row.id;
    title = row.title;
    author = row.author;
    branch = row.branch;
    base = row.base;
    state = row.state;
    latest_patchset = latest_no patchsets;
    open_threads = count `Open thread_states;
    addressed_threads = count `Addressed thread_states;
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
        patchsets |> List.find (fun (r : patchset) -> Patchset_no.equal r.n n)
      in
      `Patchset ({ review = rid; patchset } : patchset_event)
  | Batch_published n ->
      let batch =
        batches |> List.find (fun (b : batch) -> Batch_no.equal b.n n)
      in
      let threads =
        threads
        |> List.filter (fun (t : thread) ->
            batch.threads
            |> List.exists (fun (c : thread_change) ->
                Thread_no.equal t.n c.thread))
      in
      `Batch ({ review = rid; batch; threads } : batch_event)
  | Review_closed ->
      `Closed ({ review = rid; closed = closure review } : closed_event)

let new_comment (c : comment) : new_comment =
  { id = c.id; body = c.body; suggestion = c.suggestion }

let thread_events ({ review; batch; author; at } : batched)
    ({ thread; comments; state } : thread_change) : watch_event list =
  let commented (c : comment) : watch_event =
    `Comment { review; batch; author; at; comment = new_comment c; thread }
  in
  let moved : thread_event = { review; batch; author; at; thread } in
  let move : thread_state -> watch_event = function
    | `Open -> `Reopened moved
    | `Addressed -> `Addressed moved
    | `Resolved -> `Resolved moved
  in
  List.map commented comments @ (state |> Option.map move |> Option.to_list)

let verdict_events ({ review; batch; author; at } : batched) :
    verdict -> watch_event list = function
  | `Comment -> []
  | `Approve -> [ `Approved { review; batch; author; at } ]
  | `Request_changes -> [ `Changes_requested { review; batch; author; at } ]

let batch_events review (b : batch) : watch_event list =
  let batched : batched =
    { review; batch = b.n; author = b.author; at = b.submitted_at }
  in
  let note body : watch_event =
    `Note { review; batch = b.n; author = b.author; at = b.submitted_at; body }
  in
  List.concat_map (thread_events batched) b.threads
  @ (b.body |> Option.map note |> Option.to_list)
  @ verdict_events batched b.verdict

let watch_events : event -> watch_event list = function
  | `Patchset e -> [ `Patchset e ]
  | `Batch { review; batch; threads = _ } -> batch_events review batch
  | `Closed { review; closed = { by; at } } ->
      [ `Closed { review; author = by; at } ]
