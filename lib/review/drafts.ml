open Model
open Storage
open Types

let entry_view cx rid =
  let snapshots = Context.read cx (fun tx -> Store.Snapshots.all tx rid) in
  Views.draft_entry ~anchor:(Published.anchors cx snapshots)

let draft_view cx rid entries : draft =
  let view = entry_view cx rid in
  { review = rid; author = Context.actor cx; entries = List.map view entries }

let show cx rid =
  ignore (Stored_review.refresh cx rid : Store.Reviews.row);
  let entries =
    Context.read cx @@ fun tx ->
    Store.Drafts.list tx rid ~author:(Context.actor_name cx)
  in
  draft_view cx rid entries

let require_thread tx rid tn =
  if not (Store.Threads.exists tx rid tn) then
    Error.fail (Thread_not_found (rid, tn))

let find_entry tx rid ~author id =
  Store.Drafts.find tx rid ~author id
  |> Error.or_fail (Draft_entry_not_found (rid, id))

let log_drafted cx rid (e : Store.Drafts.row) =
  Log.info @@ fun m ->
  m
    (match e.action with
    | `Start_thread _ -> "drafted a thread"
    | `Reply _ -> "drafted a reply"
    | `Set_state _ -> "drafted a state change")
    (Context.done_to rid cx [ Log.entry e.id ])

(* Add an entry to the actor's draft, after [check] passes in the same
   transaction. *)
let add_entry cx rid ?(check = fun _ -> ()) action =
  let author = Context.actor_name cx in
  let review = Stored_review.refresh cx rid in
  Rules.require_open review;
  let latest = Stored_review.latest_snapshot cx rid in
  let drafted_at = Time.now () in
  let entry =
    Context.act cx @@ fun tx ->
    check tx;
    let id =
      Store.Drafts.insert tx rid ~author ~snapshot:latest.n ~drafted_at action
    in
    find_entry tx rid ~author id
  in
  log_drafted cx rid entry;
  entry_view cx rid entry

let quoted_lines cx rid (nt : New_thread.t) =
  let oid = Published.side_oid nt.side (Stored_review.latest_snapshot cx rid) in
  match Git.file_lines (Context.repo cx) oid nt.path with
  | Some lines -> Rules.quote nt.lines ~path:nt.path lines
  | None -> Error.fail (Path_not_in_snapshot (nt.path, oid))

let comment cx rid (nt : New_thread.t) =
  Stored_review.require cx rid;
  let quoted = quoted_lines cx rid nt in
  add_entry cx rid (`Start_thread { thread = nt; quoted })

let reply cx rid tn ~body ~suggestion =
  add_entry cx rid
    ~check:(fun tx -> require_thread tx rid tn)
    (`Reply { thread = tn; body; suggestion })

(* The state a thread will be in once the actor's draft is applied. *)
let drafted_state tx rid tn ~author =
  Store.Drafts.list tx rid ~author
  |> List.fold ~init:(Store.State_changes.current tx rid tn)
     @@ fun state (e : Store.Drafts.row) ->
     match e.action with
     | `Set_state c when Thread_no.equal c.thread tn -> c.state
     | `Set_state _ | `Start_thread _ | `Reply _ -> state

let set_state cx rid tn (to_ : Thread_state.t) ~body =
  let author = Context.actor_name cx in
  let review = Stored_review.find cx rid in
  Rules.require_role
    (Rules.transition_role to_)
    (Rules.transition_action to_)
    ~review author;
  add_entry cx rid
    ~check:(fun tx ->
      require_thread tx rid tn;
      let from = drafted_state tx rid tn ~author in
      Rules.require_transition tn ~from ~to_)
    (`Set_state { thread = tn; state = to_; body })

let edit cx rid id ~body =
  Rules.require_open (Stored_review.find cx rid);
  let entry =
    Context.act cx @@ fun tx ->
    let author = Context.actor_name cx in
    if not (Store.Drafts.set_body tx rid ~author id body) then
      Error.fail (Draft_entry_not_found (rid, id));
    find_entry tx rid ~author id
  in
  Log.info (fun m ->
      m "edited a draft entry" (Context.done_to rid cx [ Log.entry id ]));
  entry_view cx rid entry

let discard cx rid id =
  Stored_review.require cx rid;
  let left =
    Context.act cx @@ fun tx ->
    let author = Context.actor_name cx in
    if not (Store.Drafts.delete tx rid ~author id) then
      Error.fail (Draft_entry_not_found (rid, id));
    Store.Drafts.list tx rid ~author
  in
  Log.info (fun m ->
      m "discarded a draft entry" (Context.done_to rid cx [ Log.entry id ]));
  draft_view cx rid left

(* Applying a submitted draft entry: each writes into batch [bn]. *)

type applying = {
  tx : Store.tx;
  rid : Review_id.t;
  author : author;
  bn : Batch_no.t;
  submitted_at : Time.t;
      (** When the batch was submitted: what everything in it is dated. *)
}

let post a tn ~body ~suggestion =
  Store.Comments.insert a.tx a.rid tn ~author:a.author.name ~body ~suggestion
    ~batch:a.bn ~created_at:a.submitted_at

let apply_start_thread a (e : Store.Drafts.row) (s : Store.Drafts.start) =
  let t = s.thread in
  let tn = Store.Threads.next_no a.tx a.rid in
  Store.Threads.insert a.tx a.rid
    {
      n = tn;
      snapshot = e.snapshot;
      path = t.path;
      side = t.side;
      first = t.lines.first;
      last = t.lines.last;
      quoted = s.quoted;
      created_by = a.author;
      created_at = a.submitted_at;
    };
  post a tn ~body:t.body ~suggestion:t.suggestion

let conflict a (e : Store.Drafts.row) (c : state_change) ~found :
    conflicting_change =
  match Store.State_changes.latest a.tx a.rid c.thread with
  | Some latest ->
      {
        entry = e.id;
        thread = c.thread;
        wanted = c.state;
        found;
        conflicted_with = latest.author;
      }
  | None ->
      Format.kasprintf failwith
        "a state change on thread %a conflicts, but the thread has never \
         changed"
        Thread_no.pp c.thread

let apply_set_state a (e : Store.Drafts.row) (c : state_change) :
    conflicting_change option =
  let found = Store.State_changes.current a.tx a.rid c.thread in
  let conflict =
    match Rules.transition ~from:found ~to_:c.state with
    | Allowed ->
        Store.State_changes.insert a.tx a.rid c.thread ~author:a.author.name
          ~state:c.state ~snapshot:e.snapshot ~batch:a.bn
          ~changed_at:a.submitted_at;
        None
    | Already_there -> None
    | Not_allowed -> Some (conflict a e c ~found)
  in
  c.body |> Option.iter (fun body -> post a c.thread ~body ~suggestion:None);
  conflict

let apply_entry a (e : Store.Drafts.row) =
  match e.action with
  | `Start_thread s ->
      apply_start_thread a e s;
      None
  | `Reply r ->
      post a r.thread ~body:r.body ~suggestion:r.suggestion;
      None
  | `Set_state c -> apply_set_state a e c

let comment_on_review a body =
  Store.Review_comments.insert a.tx a.rid
    {
      n = Store.Review_comments.next_no a.tx a.rid;
      author = a.author;
      body;
      batch = Some a.bn;
      created_at = a.submitted_at;
    }

let submit cx rid verdict ~body =
  let actor = Context.actor cx in
  let review = Stored_review.refresh cx rid in
  Rules.require_open review;
  Rules.verdict_action verdict
  |> Option.iter (fun action ->
      Rules.require_role As_reviewer action ~review actor.name);
  let latest = Stored_review.latest_snapshot cx rid in
  let submitted_at = Time.now () in
  let bn, entries, conflicts =
    Context.act cx @@ fun tx ->
    let entries = Store.Drafts.list tx rid ~author:actor.name in
    Rules.require_submittable rid ~entries:(List.length entries) ~body verdict;
    let bn = Store.Batches.next_no tx rid in
    Store.Batches.insert tx rid
      { n = bn; author = actor; verdict; snapshot = latest.n; submitted_at };
    let a = { tx; rid; author = actor; bn; submitted_at } in
    Option.iter (comment_on_review a) body;
    let conflicts = List.filter_map (apply_entry a) entries in
    Store.Drafts.clear tx rid ~author:actor.name;
    Store.Reviews.update tx ?decision:(Rules.verdict_decision verdict) rid;
    Store.Events.insert tx rid (Batch_published bn) ~author:actor.name
      ~occurred_at:submitted_at;
    (bn, List.length entries, conflicts)
  in
  Log.info (fun m ->
      m "submitted a batch"
        (Context.done_to rid cx
           [
             Log.batch bn;
             Log.verdict verdict;
             Log.entries entries;
             Log.conflicts (List.length conflicts);
           ]));
  let batch = Published.read cx rid |> Published.batch_views |> Batch.find bn in
  ({ batch; conflicts } : submitted)
