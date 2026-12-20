open Types

type env = { repo : Git.repo; store : Store.t; actor : Author.t }

let with_env ~dir ~actor f =
  let repo = Git.discover dir in
  let store = Store.open_ (Store.path ~common_dir:(Git.common_dir repo)) in
  Fun.protect
    ~finally:(fun () -> Store.close store)
    (fun () -> f { repo; store; actor })

let find_review env rid =
  match Store.Reviews.find env.store rid with
  | Some r -> r
  | None -> Error.fail (Review_not_found rid)

let latest_revision env rid =
  match List.rev (Store.Revisions.all env.store rid) with
  | r :: _ -> r
  | [] -> failwith ("review " ^ Review_id.to_string rid ^ " has no revisions")

let next_revision_no (n : Revision_no.t) = Revision_no.of_int ((n :> int) + 1)

(* Record a new revision if the review's branch has moved; whether it did. *)
let sync_revisions env (review : Store.Reviews.row) =
  match review.state with
  | `Closed -> false
  | `Open | `Approved -> (
      match Git.resolve_branch env.repo review.branch with
      | None -> false
      | Some head when Oid.equal head (latest_revision env review.id).head ->
          false
      | Some head ->
          let base = Git.merge_base env.repo ~base:review.base head in
          let at = Time.now () in
          Store.transaction env.store (fun () ->
              let current = latest_revision env review.id in
              if Oid.equal current.head head then false
              else begin
                let next : revision =
                  { n = next_revision_no current.n; base; head; at }
                in
                Store.Revisions.insert env.store review.id next;
                Store.Events.insert env.store review.id
                  (Revision_published next.n) ~author:review.author ~at;
                true
              end))

(* The review, after recording a revision if its branch has moved. *)
let synced_review env rid =
  let review = find_review env rid in
  ignore (sync_revisions env review);
  review

let side_oid (side : Side.t) (rev : revision) =
  match side with `Old -> rev.base | `New -> rev.head

(* For each (revision, side) threads were started on, the paths changed on
   that side between it and the latest revision. *)
let changed_since env revisions (rows : Store.Threads.row list) =
  let latest : revision =
    match List.rev revisions with
    | r :: _ -> r
    | [] -> failwith "a review has at least one revision"
  in
  let keys =
    rows
    |> List.filter (fun (t : Store.Threads.row) ->
        not (Revision_no.equal t.revision latest.n))
    |> List.map (fun (t : Store.Threads.row) -> (t.revision, t.side))
    |> List.sort_uniq compare
  in
  List.map
    (fun ((rn, side) as key) ->
      let from =
        List.find (fun (r : revision) -> Revision_no.equal r.n rn) revisions
      in
      ( key,
        Git.changed_paths env.repo (side_oid side from) (side_oid side latest)
      ))
    keys

let thread_views env rid revisions =
  let rows = Store.Threads.visible env.store rid ~viewer:env.actor in
  let comments = Store.Comments.visible env.store rid ~viewer:env.actor in
  let states = Store.State_changes.visible env.store rid ~viewer:env.actor in
  let changed = changed_since env revisions rows in
  List.map
    (fun (t : Store.Threads.row) ->
      let outdated =
        match List.assoc_opt (t.revision, t.side) changed with
        | Some paths -> Git.String_set.mem t.path paths
        | None -> false
      in
      Views.thread ~viewer:env.actor ~review:rid ~outdated
        (List.filter
           (fun (c : Store.Comments.row) -> Thread_no.equal c.thread t.n)
           comments)
        (List.filter
           (fun (s : Store.State_changes.row) -> Thread_no.equal s.thread t.n)
           states)
        t)
    rows

let thread_view env rid tn =
  let threads = thread_views env rid (Store.Revisions.all env.store rid) in
  match List.find_opt (fun (t : thread) -> Thread_no.equal t.n tn) threads with
  | Some t -> t
  | None -> Error.fail (Thread_not_found (rid, tn))

let batch_views env rid =
  let comments = Store.Comments.visible env.store rid ~viewer:env.actor in
  let states = Store.State_changes.visible env.store rid ~viewer:env.actor in
  List.map
    (fun (b : Store.Batches.row) ->
      Views.batch ~touched:(Views.touched comments states b.n) b)
    (Store.Batches.all env.store rid)

let review_view env rid =
  let row = find_review env rid in
  let revisions = Store.Revisions.all env.store rid in
  Views.review row revisions (thread_views env rid revisions)

(* Reviews *)

let request env ~title ~body ~base =
  let branch = Git.current_branch env.repo in
  let head =
    match Git.resolve_branch env.repo branch with
    | Some h -> h
    | None -> Error.fail (Branch_not_found branch)
  in
  let fork = Git.merge_base env.repo ~base head in
  let at = Time.now () in
  let rid =
    Store.transaction env.store (fun () ->
        Option.iter
          (fun existing -> Error.fail (Open_review_exists (branch, existing)))
          (Store.Reviews.live_on_branch env.store branch);
        let rid =
          Store.Reviews.insert env.store ~title ~body ~author:env.actor ~branch
            ~base ~at
        in
        let first : revision =
          { n = Revision_no.of_int 1; base = fork; head; at }
        in
        Store.Revisions.insert env.store rid first;
        Store.Events.insert env.store rid (Revision_published first.n)
          ~author:env.actor ~at;
        rid)
  in
  review_view env rid

let list env state =
  List.map
    (fun (row : Store.Reviews.row) ->
      ignore (sync_revisions env row);
      let revisions = Store.Revisions.all env.store row.id in
      Views.summary row revisions (thread_views env row.id revisions))
    (Store.Reviews.list env.store state)

let show env rid =
  let row = synced_review env rid in
  let revisions = Store.Revisions.all env.store rid in
  let threads = thread_views env rid revisions in
  Views.detail row revisions threads (batch_views env rid)

let threads env rid state =
  ignore (synced_review env rid);
  let all = thread_views env rid (Store.Revisions.all env.store rid) in
  match state with
  | None -> all
  | Some s -> List.filter (fun (t : thread) -> t.state = s) all

let close env rid =
  let review = synced_review env rid in
  Rules.require_live review;
  Rules.require_role As_author Close_review ~review env.actor;
  let at = Time.now () in
  Store.transaction env.store (fun () ->
      Store.Reviews.set_state env.store rid `Closed;
      Store.Events.insert env.store rid Review_closed ~author:env.actor ~at);
  review_view env rid

(* Drafts *)

let comment env rid (nt : New_thread.t) =
  let review = synced_review env rid in
  Rules.require_live review;
  let latest = latest_revision env rid in
  let oid = side_oid nt.side latest in
  let lines =
    match Git.file_lines env.repo oid nt.path with
    | Some ls -> ls
    | None -> Error.fail (Path_not_in_revision (nt.path, oid))
  in
  let quoted = Rules.quote nt.lines ~path:nt.path lines in
  let at = Time.now () in
  let tn =
    Store.transaction env.store (fun () ->
        let tn = Store.Threads.next_no env.store rid in
        Store.Threads.insert env.store rid
          {
            n = tn;
            revision = latest.n;
            path = nt.path;
            side = nt.side;
            first = nt.lines.first;
            last = nt.lines.last;
            quoted;
            created_by = env.actor;
          };
        ignore
          (Store.Comments.insert env.store rid tn ~author:env.actor
             ~body:nt.body ~suggestion:nt.suggestion ~at);
        tn)
  in
  thread_view env rid tn

let reply env rid tn body =
  let review = synced_review env rid in
  Rules.require_live review;
  ignore (thread_view env rid tn);
  let at = Time.now () in
  let id =
    Store.transaction env.store (fun () ->
        Store.Comments.insert env.store rid tn ~author:env.actor ~body
          ~suggestion:None ~at)
  in
  match
    List.find_opt
      (fun (c : comment) -> Comment_id.equal c.id id)
      (thread_view env rid tn).comments
  with
  | Some c -> c
  | None -> failwith "reply: the comment just written is missing"

let change_thread_state env rid tn (to_ : Thread_state.t) ~body =
  let review = synced_review env rid in
  Rules.require_live review;
  Rules.require_role
    (Rules.transition_role to_)
    (Rules.transition_action to_)
    ~review env.actor;
  let thread = thread_view env rid tn in
  let from = Option.value thread.pending_state ~default:thread.state in
  Rules.require_transition tn ~from ~to_;
  let latest = latest_revision env rid in
  let at = Time.now () in
  Store.transaction env.store (fun () ->
      Store.State_changes.insert env.store rid tn ~author:env.actor ~state:to_
        ~revision:latest.n ~at;
      Option.iter
        (fun body ->
          ignore
            (Store.Comments.insert env.store rid tn ~author:env.actor ~body
               ~suggestion:None ~at))
        body);
  thread_view env rid tn

let addressed env rid tn ~body = change_thread_state env rid tn `Addressed ~body
let resolve env rid tn = change_thread_state env rid tn `Resolved ~body:None
let reopen env rid tn ~body = change_thread_state env rid tn `Open ~body

let submit env rid verdict ~body =
  let review = synced_review env rid in
  Rules.require_live review;
  Option.iter
    (fun action -> Rules.require_role As_reviewer action ~review env.actor)
    (Rules.verdict_action verdict);
  let latest = latest_revision env rid in
  let at = Time.now () in
  let bn =
    Store.transaction env.store (fun () ->
        let bn = Store.Batches.next_no env.store rid in
        let published =
          Store.Batches.publish_drafts env.store rid ~author:env.actor bn
        in
        Rules.require_submittable rid ~published ~body verdict;
        Store.Batches.insert env.store rid
          { n = bn; author = env.actor; verdict; body; revision = latest.n; at };
        Option.iter
          (Store.Reviews.set_state env.store rid)
          (Rules.verdict_state verdict);
        Store.Events.insert env.store rid (Batch_published bn) ~author:env.actor
          ~at;
        bn)
  in
  match
    List.find_opt
      (fun (b : batch) -> Batch_no.equal b.n bn)
      (batch_views env rid)
  with
  | Some b -> b
  | None -> failwith "submit: the batch just written is missing"

(* Events *)

let event_view rid revisions threads batches (e : Store.Events.row) : event =
  match e.kind with
  | Revision_published n ->
      let revision =
        List.find (fun (r : revision) -> Revision_no.equal r.n n) revisions
      in
      `Revision ({ review = rid; revision } : revision_event)
  | Batch_published n ->
      let batch = List.find (fun (b : batch) -> Batch_no.equal b.n n) batches in
      let threads =
        List.filter
          (fun (t : thread) -> List.exists (Thread_no.equal t.n) batch.threads)
          threads
      in
      `Batch ({ review = rid; batch; threads } : batch_event)
  | Review_closed -> `Closed ({ review = rid } : closed_event)

let pending_events env rid =
  ignore (synced_review env rid);
  let from = Store.Cursors.get env.store rid env.actor in
  let rows = Store.Events.after env.store rid ~viewer:env.actor from in
  let revisions = Store.Revisions.all env.store rid in
  let events =
    List.map
      (event_view rid revisions
         (thread_views env rid revisions)
         (batch_views env rid))
      rows
  in
  let last = Store.Events.last_seq env.store rid in
  Store.transaction env.store (fun () ->
      Store.Cursors.set env.store rid env.actor last);
  events

type watch_mode = Follow | Once

let poll_seconds = 0.02
let polls_per_git_check = 50

let watch ?(sleep = Unix.sleepf) env rid mode emit =
  let finished events =
    match mode with
    | Once when events <> [] -> true
    | Once | Follow -> (find_review env rid).state = `Closed
  in
  let rec go seen tick =
    let moved =
      tick mod polls_per_git_check = 0
      && sync_revisions env (find_review env rid)
    in
    let version = Store.data_version env.store in
    if seen = Some version && not moved then begin
      sleep poll_seconds;
      go seen (tick + 1)
    end
    else begin
      let events = pending_events env rid in
      List.iter emit events;
      if not (finished events) then go (Some version) (tick + 1)
    end
  in
  go None 0
