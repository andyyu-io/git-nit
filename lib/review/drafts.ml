open Model
open Storage
open Types

let entry_view session rid =
  let patchsets =
    Store.read (Context.store session) (fun tx -> Store.Patchsets.all tx rid)
  in
  Views.draft_entry ~anchor:(Snapshot.anchors session patchsets)

let draft_view session rid entries : draft =
  let view = entry_view session rid in
  {
    review = rid;
    author = Context.actor session;
    entries = List.map view entries;
  }

let show session rid =
  ignore (Stored_review.synced session rid);
  draft_view session rid
    (Store.read (Context.store session) (fun tx ->
         Store.Drafts.list tx rid ~author:(Context.actor session).name))

let require_thread tx rid tn =
  if not (Store.Threads.exists tx rid tn) then
    Error.fail (Thread_not_found (rid, tn))

let find_entry tx rid ~author id =
  match
    List.find_opt
      (fun (e : Store.Drafts.row) -> Draft_entry_id.equal e.id id)
      (Store.Drafts.list tx rid ~author)
  with
  | Some e -> e
  | None -> Error.fail (Draft_entry_not_found (rid, id))

let log_drafted session rid (e : Store.Drafts.row) =
  Log.info @@ fun m ->
  m "%s"
    (match e.action with
    | `Start_thread _ -> "drafted a thread"
    | `Reply _ -> "drafted a reply"
    | `Set_state _ -> "drafted a state change")
    ~tags:(Logs.Tag.add Log.entry e.id (Context.done_to rid session))

(* Add an entry to the actor's draft, after [check] passes in the same
   transaction. *)
let add_entry session rid ?(check = fun _ -> ()) action =
  let review = Stored_review.synced session rid in
  Rules.require_live review;
  let latest = Stored_review.latest_patchset session rid in
  let drafted_at = Time.now () in
  let entry =
    Context.act session (fun tx ->
        check tx;
        let id =
          Store.Drafts.insert tx rid ~author:(Context.actor session).name
            ~patchset:latest.n ~drafted_at action
        in
        find_entry tx rid ~author:(Context.actor session).name id)
  in
  log_drafted session rid entry;
  entry_view session rid entry

let quoted_lines session rid (nt : New_thread.t) =
  let oid =
    Snapshot.side_oid nt.side (Stored_review.latest_patchset session rid)
  in
  match Git.file_lines (Context.repo session) oid nt.path with
  | Some lines -> Rules.quote nt.lines ~path:nt.path lines
  | None -> Error.fail (Path_not_in_patchset (nt.path, oid))

let comment session rid (nt : New_thread.t) =
  ignore (Stored_review.find session rid);
  let quoted = quoted_lines session rid nt in
  add_entry session rid (`Start_thread { thread = nt; quoted })

let reply session rid tn ~body ~suggestion =
  add_entry session rid
    ~check:(fun tx -> require_thread tx rid tn)
    (`Reply { thread = tn; body; suggestion })

(* The state a thread will be in once the actor's draft is applied. *)
let drafted_state tx rid tn ~author =
  List.fold_left
    (fun state (e : Store.Drafts.row) ->
      match e.action with
      | `Set_state c when Thread_no.equal c.thread tn -> c.state
      | `Set_state _ | `Start_thread _ | `Reply _ -> state)
    (Store.State_changes.current tx rid tn)
    (Store.Drafts.list tx rid ~author)

let set_state session rid tn (to_ : Thread_state.t) ~body =
  let review = Stored_review.find session rid in
  Rules.require_role
    (Rules.transition_role to_)
    (Rules.transition_action to_)
    ~review (Context.actor session).name;
  add_entry session rid
    ~check:(fun tx ->
      require_thread tx rid tn;
      let from = drafted_state tx rid tn ~author:(Context.actor session).name in
      Rules.require_transition tn ~from ~to_)
    (`Set_state { thread = tn; state = to_; body })

let edit session rid id ~body =
  Rules.require_live (Stored_review.find session rid);
  let entry =
    Context.act session (fun tx ->
        let author = (Context.actor session).name in
        if not (Store.Drafts.set_body tx rid ~author id body) then
          Error.fail (Draft_entry_not_found (rid, id));
        find_entry tx rid ~author id)
  in
  Log.info (fun m ->
      m "edited a draft entry"
        ~tags:(Logs.Tag.add Log.entry id (Context.done_to rid session)));
  entry_view session rid entry

let discard session rid id =
  ignore (Stored_review.find session rid);
  let left =
    Store.write (Context.store session) (fun tx ->
        let author = (Context.actor session).name in
        if not (Store.Drafts.delete tx rid ~author id) then
          Error.fail (Draft_entry_not_found (rid, id));
        Store.Drafts.list tx rid ~author)
  in
  Log.info (fun m ->
      m "discarded a draft entry"
        ~tags:(Logs.Tag.add Log.entry id (Context.done_to rid session)));
  draft_view session rid left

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
      patchset = e.patchset;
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
          ~state:c.state ~patchset:e.patchset ~batch:a.bn
          ~changed_at:a.submitted_at;
        None
    | Already_there -> None
    | Not_allowed -> Some (conflict a e c ~found)
  in
  Option.iter (fun body -> post a c.thread ~body ~suggestion:None) c.body;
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

let submit session rid verdict ~body =
  let review = Stored_review.synced session rid in
  Rules.require_live review;
  Option.iter
    (fun action ->
      Rules.require_role As_reviewer action ~review (Context.actor session).name)
    (Rules.verdict_action verdict);
  let latest = Stored_review.latest_patchset session rid in
  let submitted_at = Time.now () in
  let bn, entries, conflicts =
    Context.act session (fun tx ->
        let entries =
          Store.Drafts.list tx rid ~author:(Context.actor session).name
        in
        Rules.require_submittable rid ~entries:(List.length entries) ~body
          verdict;
        let bn = Store.Batches.next_no tx rid in
        Store.Batches.insert tx rid
          {
            n = bn;
            author = Context.actor session;
            verdict;
            body;
            patchset = latest.n;
            submitted_at;
          };
        let a = { tx; rid; author = Context.actor session; bn; submitted_at } in
        let conflicts = List.filter_map (apply_entry a) entries in
        Store.Drafts.clear tx rid ~author:(Context.actor session).name;
        Option.iter
          (Store.Reviews.set_state tx rid)
          (Rules.verdict_state verdict);
        Store.Events.insert tx rid (Batch_published bn)
          ~author:(Context.actor session).name ~occurred_at:submitted_at;
        (bn, List.length entries, conflicts))
  in
  Log.info (fun m ->
      m "submitted a batch"
        ~tags:
          Logs.Tag.(
            Context.done_to rid session
            |> add Log.batch bn |> add Log.verdict verdict
            |> add Log.entries entries
            |> add Log.conflicts (List.length conflicts)));
  let batch =
    List.find
      (fun (b : batch) -> Batch_no.equal b.n bn)
      (Snapshot.batch_views (Snapshot.read session rid))
  in
  ({ batch; conflicts } : submitted)
