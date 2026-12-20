open Types

type env = {
  repo : Git.repo;
  store : Store.t;
  actor : Author.t;
  clock : float Eio.Time.clock_ty Eio.Resource.t;
}

let with_env (stdenv : Eio_unix.Stdenv.base) ~dir ~actor f =
  let repo = Git.discover (Eio.Stdenv.process_mgr stdenv) dir in
  let store = Store.open_ (Store.path ~common_dir:(Git.common_dir repo)) in
  Fun.protect
    ~finally:(fun () -> Store.close store)
    (fun () -> f { repo; store; actor; clock = Eio.Stdenv.clock stdenv })

let latest_in tx rid : revision =
  match List.rev (Store.Revisions.all tx rid) with
  | r :: _ -> r
  | [] ->
      Format.kasprintf failwith "review %a has no revisions" Review_id.pp rid

let latest_revision env rid = Store.read env.store (fun tx -> latest_in tx rid)

let find_review env rid =
  match Store.read env.store (fun tx -> Store.Reviews.find tx rid) with
  | Some r -> r
  | None -> Error.fail (Review_not_found rid)

let next_revision_no n = Revision_no.of_int (Revision_no.to_int n + 1)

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
          Store.write env.store (fun tx ->
              let current = latest_in tx review.id in
              if Oid.equal current.head head then false
              else begin
                let next : revision =
                  { n = next_revision_no current.n; base; head; at }
                in
                Store.Revisions.insert tx review.id next;
                Store.Events.insert tx review.id (Revision_published next.n)
                  ~author:review.author ~at;
                true
              end))

(* The review, after recording a revision if its branch has moved. *)
let synced_review env rid =
  let review = find_review env rid in
  ignore (sync_revisions env review);
  review

let side_oid (side : Side.t) (rev : revision) =
  match side with `Old -> rev.base | `New -> rev.head

(* Everything the actor may see of a review, read at one moment. *)
type snapshot = {
  revisions : revision list;
  threads : Store.Threads.row list;
  comments : Store.Comments.row list;
  states : Store.State_changes.row list;
  batches : Store.Batches.row list;
}

let snapshot_in tx ~viewer rid =
  {
    revisions = Store.Revisions.all tx rid;
    threads = Store.Threads.visible tx rid ~viewer;
    comments = Store.Comments.visible tx rid ~viewer;
    states = Store.State_changes.visible tx rid ~viewer;
    batches = Store.Batches.all tx rid;
  }

let snapshot env rid =
  Store.read env.store (fun tx -> snapshot_in tx ~viewer:env.actor rid)

(* For each (revision, side) threads were started on, the paths changed on
   that side between it and the latest revision. *)
let changed_since env (s : snapshot) =
  let latest : revision =
    match List.rev s.revisions with
    | r :: _ -> r
    | [] -> failwith "a review has at least one revision"
  in
  s.threads
  |> List.filter (fun (t : Store.Threads.row) ->
      not (Revision_no.equal t.revision latest.n))
  |> List.map (fun (t : Store.Threads.row) -> (t.revision, t.side))
  |> List.sort_uniq compare
  |> List.map (fun ((rn, side) as key) ->
      let from =
        List.find (fun (r : revision) -> Revision_no.equal r.n rn) s.revisions
      in
      ( key,
        Git.changed_paths env.repo (side_oid side from) (side_oid side latest)
      ))

let thread_views env rid (s : snapshot) =
  let changed = changed_since env s in
  List.map
    (fun (t : Store.Threads.row) ->
      let anchor =
        match List.assoc_opt (t.revision, t.side) changed with
        | Some paths when Git.String_set.mem t.path paths -> `Outdated
        | Some _ | None -> `Current
      in
      Views.thread ~viewer:env.actor ~review:rid ~anchor
        (List.filter
           (fun (c : Store.Comments.row) -> Thread_no.equal c.thread t.n)
           s.comments)
        (List.filter
           (fun (st : Store.State_changes.row) -> Thread_no.equal st.thread t.n)
           s.states)
        t)
    s.threads

let batch_views (s : snapshot) =
  List.map
    (fun (b : Store.Batches.row) ->
      Views.batch ~touched:(Views.touched s.comments s.states b.n) b)
    s.batches

let thread_view env rid tn =
  match
    List.find_opt
      (fun (t : thread) -> Thread_no.equal t.n tn)
      (thread_views env rid (snapshot env rid))
  with
  | Some t -> t
  | None -> Error.fail (Thread_not_found (rid, tn))

let review_view env rid =
  let row = find_review env rid in
  let s = snapshot env rid in
  Views.review row s.revisions (thread_views env rid s)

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
    Store.write env.store (fun tx ->
        Option.iter
          (fun existing -> Error.fail (Open_review_exists (branch, existing)))
          (Store.Reviews.live_on_branch tx branch);
        let rid =
          Store.Reviews.insert tx ~title ~body ~author:env.actor ~branch ~base
            ~at
        in
        let first : revision =
          { n = Revision_no.of_int 1; base = fork; head; at }
        in
        Store.Revisions.insert tx rid first;
        Store.Events.insert tx rid (Revision_published first.n)
          ~author:env.actor ~at;
        rid)
  in
  review_view env rid

let list env state =
  List.map
    (fun (row : Store.Reviews.row) ->
      ignore (sync_revisions env row);
      let s = snapshot env row.id in
      Views.summary row s.revisions (thread_views env row.id s))
    (Store.read env.store (fun tx -> Store.Reviews.list tx state))

let show env rid =
  let row = synced_review env rid in
  let s = snapshot env rid in
  Views.detail row s.revisions (thread_views env rid s) (batch_views s)

let threads env rid state =
  ignore (synced_review env rid);
  let all = thread_views env rid (snapshot env rid) in
  match state with
  | None -> all
  | Some st -> List.filter (fun (t : thread) -> t.state = st) all

let close env rid =
  let review = synced_review env rid in
  Rules.require_live review;
  Rules.require_role As_author Close_review ~review env.actor;
  let at = Time.now () in
  Store.write env.store (fun tx ->
      Store.Reviews.set_state tx rid `Closed;
      Store.Events.insert tx rid Review_closed ~author:env.actor ~at);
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
    Store.write env.store (fun tx ->
        let tn = Store.Threads.next_no tx rid in
        Store.Threads.insert tx rid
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
          (Store.Comments.insert tx rid tn ~author:env.actor ~body:nt.body
             ~suggestion:nt.suggestion ~at);
        tn)
  in
  thread_view env rid tn

let reply env rid tn body =
  let review = synced_review env rid in
  Rules.require_live review;
  ignore (thread_view env rid tn);
  let at = Time.now () in
  let id =
    Store.write env.store (fun tx ->
        Store.Comments.insert tx rid tn ~author:env.actor ~body ~suggestion:None
          ~at)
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
  Store.write env.store (fun tx ->
      Store.State_changes.insert tx rid tn ~author:env.actor ~state:to_
        ~revision:latest.n ~at;
      Option.iter
        (fun body ->
          ignore
            (Store.Comments.insert tx rid tn ~author:env.actor ~body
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
    Store.write env.store (fun tx ->
        let bn = Store.Batches.next_no tx rid in
        let published =
          Store.Batches.publish_drafts tx rid ~author:env.actor bn
        in
        Rules.require_submittable rid ~published ~body verdict;
        Store.Batches.insert tx rid
          { n = bn; author = env.actor; verdict; body; revision = latest.n; at };
        Option.iter
          (Store.Reviews.set_state tx rid)
          (Rules.verdict_state verdict);
        Store.Events.insert tx rid (Batch_published bn) ~author:env.actor ~at;
        bn)
  in
  match
    List.find_opt
      (fun (b : batch) -> Batch_no.equal b.n bn)
      (batch_views (snapshot env rid))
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
  let rows, last, s =
    Store.read env.store (fun tx ->
        let from = Store.Cursors.get tx rid env.actor in
        ( Store.Events.after tx rid ~viewer:env.actor from,
          Store.Events.last_seq tx rid,
          snapshot_in tx ~viewer:env.actor rid ))
  in
  let events =
    List.map
      (event_view rid s.revisions (thread_views env rid s) (batch_views s))
      rows
  in
  Store.write env.store (fun tx -> Store.Cursors.set tx rid env.actor last);
  events

type watch_mode = Follow | Once

let poll_seconds = 0.02
let polls_per_git_check = 50

let watch env rid mode emit =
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
    let version = Store.read env.store Store.data_version in
    if seen = Some version && not moved then begin
      Eio.Time.sleep env.clock poll_seconds;
      go seen (tick + 1)
    end
    else begin
      let events = pending_events env rid in
      List.iter emit events;
      if not (finished events) then go (Some version) (tick + 1)
    end
  in
  go None 0
