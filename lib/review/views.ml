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

let latest_change states : Store.State_changes.row option = List.last_opt states

(* The patchset something was published on, and its head. A commit may be the
   head of a patchset here too. *)
let version patchsets : Published.made_on -> Patchset_no.t option * Oid.t =
  function
  | Patchset n -> (Some n, (Patchset.find n patchsets).head)
  | Commit oid ->
      let patchset =
        patchsets |> List.find_opt (fun (p : patchset) -> Oid.equal p.head oid)
      in
      (Option.map (fun (p : patchset) -> p.n) patchset, oid)

let thread ~review ~patchsets ~anchor ~valid_transitions comments
    (t : Published.thread) : thread =
  let patchset, commit = version patchsets t.made_on in
  {
    review;
    n = t.n;
    patchset;
    commit;
    path = t.path;
    side = t.side;
    line_start = t.lines.first;
    line_end = t.lines.last;
    quoted = t.quoted;
    created_by = t.created_by;
    created_at = t.created_at;
    anchor;
    state = t.state;
    valid_transitions = valid_transitions t.state;
    addressed_in = t.addressed_in;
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
              anchor ~made_on:(Published.Patchset e.patchset) ~side:t.side
                ~path:t.path t.lines;
          }
    | (`Reply _ | `Set_state _) as action -> action
  in
  { id = e.id; patchset = e.patchset; drafted_at = e.drafted_at; action }

let thread_changes comments states (b : Batch_no.t) : thread_change list =
  let comments = comments |> Store.Comments.in_batch b in
  let states = states |> Store.State_changes.in_batch b in
  let change thread : thread_change =
    {
      thread;
      comments = comments |> Store.Comments.in_thread thread |> List.map comment;
      state =
        states
        |> Store.State_changes.in_thread thread
        |> latest_change
        |> Option.map (fun (s : Store.State_changes.row) -> s.state);
    }
  in
  List.map (fun (c : Store.Comments.row) -> c.thread) comments
  @ List.map (fun (s : Store.State_changes.row) -> s.thread) states
  |> List.sort_uniq Thread_no.compare
  |> List.map change

let batch ~viewer ~patchsets ~threads ~comment (b : Published.batch) : batch =
  {
    n = b.n;
    author = b.author;
    verdict = b.verdict;
    comment;
    dismissed = b.dismissed;
    is_yours =
      (match b.writer with
      | By_name -> Author.equal b.author.name viewer
      | Viewer -> true
      | Someone_else -> false);
    patchset =
      Option.bind b.made_on (fun made_on ->
          let patchset, _ = version patchsets made_on in
          patchset);
    threads;
    submitted_at = b.submitted_at;
  }

let latest_no patchsets = (Patchset.latest patchsets).n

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
    created_at = row.created_at;
    updated_at = row.updated_at;
    pull_request = row.pull_request;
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
    created_at = row.created_at;
    updated_at = row.updated_at;
    pull_request = row.pull_request;
    body = row.body;
    patchsets;
  }

let detail ~verdicts ~valid_transitions (row : Store.Reviews.row) patchsets
    threads batches comments : review_detail =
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
    created_at = row.created_at;
    updated_at = row.updated_at;
    pull_request = row.pull_request;
    body = row.body;
    patchsets;
    batches;
    comments;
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

let event (review : Store.Reviews.row) patchsets threads batches comments
    (e : Store.Events.row) : event =
  let rid = review.id in
  match e.kind with
  | Patchset_published n ->
      let patchset = patchsets |> Patchset.find n in
      `Patchset ({ review = rid; patchset } : patchset_event)
  | Batch_published n ->
      let batch = batches |> Batch.find n in
      let threads =
        threads
        |> List.filter @@ fun (t : thread) ->
           batch.threads
           |> List.exists @@ fun (c : thread_change) ->
              Thread_no.equal t.n c.thread
      in
      `Batch ({ review = rid; batch; threads } : batch_event)
  | Review_comment_published n ->
      let comment = comments |> Review_comment.find n in
      `Review_comment
        ({ review = rid; comment } : review_comment_published_event)
  | Review_closed ->
      `Closed ({ review = rid; closed = closure review } : closed_event)
  | Mirror_synced -> `Synced { review = rid }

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

let review_comment_event review
    ({ n = _; author; body; batch; created_at } : review_comment) : watch_event
    =
  `Review_comment { review; batch; author; at = created_at; body }

let batch_events review (b : batch) : watch_event list =
  let batched : batched =
    { review; batch = b.n; author = b.author; at = b.submitted_at }
  in
  List.concat_map (thread_events batched) b.threads
  @ (b.comment |> Option.map (review_comment_event review) |> Option.to_list)
  @ verdict_events batched b.verdict

let watch_events : event -> watch_event list = function
  | `Patchset e -> [ `Patchset e ]
  | `Batch { review; batch; threads = _ } -> batch_events review batch
  | `Review_comment { review; comment } ->
      [ review_comment_event review comment ]
  | `Closed { review; closed = { by; at } } ->
      [ `Closed { review; author = by; at } ]
  | `Synced _ -> []
