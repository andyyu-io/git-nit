open Model
open Storage
open Types

let entry_view cx rid =
  let patchsets = Context.read cx (fun tx -> Store.Patchsets.all tx rid) in
  let review = Stored_review.find cx rid in
  Views.draft_entry ~anchor:(Snapshot.anchors cx review patchsets)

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

let published_in tx (review : Store.Reviews.row) =
  let (module Source) = Sources.of_review review in
  Source.read tx review

let find_thread tx (review : Store.Reviews.row) tn =
  Published.find_thread (published_in tx review) tn
  |> Error.or_fail (Thread_not_found (review.id, tn))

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
let add_entry cx rid ?(check = fun _ _ -> ()) action =
  let author = Context.actor_name cx in
  let review = Stored_review.refresh cx rid in
  Rules.require_live review;
  Rules.require_may_write review (Context.actor cx);
  let latest = Stored_review.latest_patchset cx rid in
  let drafted_at = Time.now () in
  let entry =
    Context.act cx @@ fun tx ->
    check tx review;
    let id =
      Store.Drafts.insert tx rid ~author ~patchset:latest.n ~drafted_at action
    in
    find_entry tx rid ~author id
  in
  log_drafted cx rid entry;
  entry_view cx rid entry

let quoted_lines cx rid (nt : New_thread.t) =
  let oid = Snapshot.side_oid nt.side (Stored_review.latest_patchset cx rid) in
  match Git.file_lines (Context.repo cx) oid nt.path with
  | Some lines -> Rules.quote nt.lines ~path:nt.path lines
  | None -> Error.fail (Path_not_in_patchset (nt.path, oid))

let comment cx rid (nt : New_thread.t) =
  let review = Stored_review.find cx rid in
  let quoted = quoted_lines cx rid nt in
  review.pull_request
  |> Option.iter (fun (p : pull_request) ->
      Forge_publishing.require_commentable cx p.forge
        (Stored_review.latest_patchset cx rid)
        nt);
  add_entry cx rid (`Start_thread { thread = nt; quoted })

let reply cx rid tn ~body ~suggestion =
  add_entry cx rid
    ~check:(fun tx review ->
      ignore (find_thread tx review tn : Published.thread))
    (`Reply { thread = tn; body; suggestion })

(* The state a thread will be in once the actor's draft is applied. *)
let drafted_state tx rid (thread : Published.thread) ~author =
  Store.Drafts.list tx rid ~author
  |> List.fold ~init:thread.state @@ fun state (e : Store.Drafts.row) ->
     match e.action with
     | `Set_state c when Thread_no.equal c.thread thread.n -> c.state
     | `Set_state _ | `Start_thread _ | `Reply _ -> state

(* Whether the actor may move a thread that their draft leaves in [from]. *)
let require_move cx (review : Store.Reviews.row) (thread : Published.thread)
    ~from ~to_ =
  match thread.moves with
  | By_role ->
      Rules.require_role
        (Rules.transition_role to_)
        (Rules.transition_action to_)
        ~review (Context.actor_name cx);
      Rules.require_transition thread.n ~from ~to_
  | Only given ->
      if not (List.mem to_ (thread.state :: given)) then
        Error.fail (Invalid_thread_transition (thread.n, from, to_))

let set_state cx rid tn (to_ : Thread_state.t) ~body =
  let author = Context.actor_name cx in
  add_entry cx rid
    ~check:(fun tx review ->
      let thread = find_thread tx review tn in
      let from = drafted_state tx rid thread ~author in
      require_move cx review thread ~from ~to_)
    (`Set_state { thread = tn; state = to_; body })

let edit cx rid id ~body =
  Rules.require_live (Stored_review.find cx rid);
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

let require_verdict cx (review : Store.Reviews.row) verdict =
  let allowed = Snapshot.read cx review.id |> Snapshot.verdicts cx in
  Rules.verdict_action verdict
  |> Option.iter @@ fun action ->
     if not (List.mem verdict allowed) then Error.fail (Reviewer_only action)

let submit cx rid verdict ~body =
  let review = Stored_review.refresh cx rid in
  Rules.require_live review;
  Rules.require_may_write review (Context.actor cx);
  require_verdict cx review verdict;
  let { batch; entries; conflicts; failures } : Published.outcome =
    match review.pull_request with
    | Some pull_request ->
        Forge_publishing.publish cx review pull_request verdict ~body
    | None ->
        Local.publish cx review verdict ~body
          ~patchset:(Stored_review.latest_patchset cx rid).n
  in
  Log.info (fun m ->
      m "submitted a batch"
        (Context.done_to rid cx
           ((batch |> Option.map Log.batch |> Option.to_list)
           @ [
               Log.verdict verdict;
               Log.entries entries;
               Log.conflicts (List.length conflicts);
             ])));
  let batch =
    batch
    |> Option.map @@ fun n ->
       Snapshot.read cx rid |> Snapshot.batch_views cx |> Batch.find n
  in
  ({ batch; conflicts; failures } : submitted)
