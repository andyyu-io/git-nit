open Types

type env = {
  repo : Git.repo;
  store : Store.t;
  actor : author;
  clock : float Eio.Time.clock_ty Eio.Resource.t;
}

let git_user repo =
  match Git.user_name repo with
  | Some name -> Author.of_string name
  | None -> Error.fail No_author

let actor_of repo : Identity.t -> author = function
  | Named author -> author
  | Git_user -> { name = git_user repo; kind = `Person }

let actor env = env.actor
let acting_as env actor = { env with actor }
let authors env = Store.read env.store Store.Authors.all

let with_env (stdenv : Eio_unix.Stdenv.base) ~last_migration ~dir ~actor f =
  let repo = Git.discover (Eio.Stdenv.process_mgr stdenv) dir in
  let actor = actor_of repo actor in
  Eio.Switch.run @@ fun sw ->
  let store =
    Store.open_ ~sw
      ~stdenv:(stdenv :> Caqti_eio.stdenv)
      (Store.path ~common_dir:(Git.common_dir repo))
      last_migration
  in
  Fun.protect
    ~finally:(fun () -> Store.close store)
    (fun () -> f { repo; store; actor; clock = Eio.Stdenv.clock stdenv })

(* Record the kind the actor acts as the first time their name acts; fail if
   it acted as the other kind before. *)
let claim_kind tx (actor : author) =
  match (Store.Authors.kind tx actor.name, actor.kind) with
  | None, _ -> Store.Authors.insert tx actor
  | Some `Person, `Person | Some `Agent, `Agent -> ()
  | Some ((`Person | `Agent) as acted_as), claimed ->
      Error.fail
        (Author_kind_mismatch { author = actor.name; acted_as; claimed })

(* A write that records something the actor did. *)
let act env f =
  Store.write env.store (fun tx ->
      claim_kind tx env.actor;
      f tx)

let require_commit env oid =
  if not (Git.commit_exists env.repo oid) then Error.fail (Commit_not_found oid)

let commits env ~from ~to_ =
  require_commit env from;
  require_commit env to_;
  Git.commits env.repo ~from ~to_

let diff env ~from ~to_ =
  require_commit env from;
  require_commit env to_;
  Git.diff env.repo ~from ~to_

let blob env id =
  match Git.blob env.repo id with
  | Some contents -> contents
  | None -> Error.fail (Blob_not_found id)

let commit env oid =
  match Git.commit env.repo oid with
  | Some c -> c
  | None -> Error.fail (Commit_not_found oid)

(* Branches *)

let default_base = "main"

(* A branch's base and where the base branch points, if it exists. *)
type base = { name : string; head : Oid.t option }

(* The live review on a branch and the base it compares with. *)
let review_and_base env name =
  let review =
    Store.read env.store (fun tx ->
        Option.bind (Store.Reviews.live_on_branch tx name) (fun rid ->
            Store.Reviews.find tx rid))
  in
  let base =
    match review with
    | Some (r : Store.Reviews.row) -> r.base
    | None -> default_base
  in
  ( Option.map (fun (r : Store.Reviews.row) -> r.id) review,
    { name = base; head = Git.resolve_branch env.repo base } )

let comparison env base (head : Oid.t) : branch_comparison option =
  Option.map
    (fun base_head ->
      {
        base = base.name;
        ahead = Git.count env.repo ~from:base_head ~to_:head;
        behind = Git.count env.repo ~from:head ~to_:base_head;
      })
    base.head

let find_commit (commits : commit list) oid =
  match List.find_opt (fun (c : commit) -> Oid.equal c.oid oid) commits with
  | Some c -> c
  | None -> Format.kasprintf failwith "no commit %a among the heads" Oid.pp oid

let newest_first (a : branch) (b : branch) =
  match Time.compare b.head.authored_at a.head.authored_at with
  | 0 -> String.compare a.name b.name
  | n -> n

let branches env =
  let heads = Git.branches env.repo in
  let commits =
    Git.commits_at env.repo
      (List.sort_uniq
         (fun a b -> String.compare (Oid.to_string a) (Oid.to_string b))
         (List.map (fun (h : Git.branch_head) -> h.head) heads))
  in
  List.sort newest_first
    (List.map
       (fun (h : Git.branch_head) : branch ->
         let review, base = review_and_base env h.name in
         {
           name = h.name;
           head = find_commit commits h.head;
           compared = comparison env base h.head;
           review;
         })
       heads)

let branch env name : branch_detail =
  let head =
    match Git.resolve_branch env.repo name with
    | Some h -> h
    | None -> Error.fail (Branch_not_found name)
  in
  let review, base = review_and_base env name in
  {
    name;
    head = commit env head;
    compared = comparison env base head;
    review;
    commits =
      Option.map
        (fun base_head -> Git.commits env.repo ~from:base_head ~to_:head)
        base.head;
  }

let keymap env = Keys.keymap (Git.config_section env.repo Key_action.section)
let themes env = Themes.themes (Git.config_section env.repo Appearance.section)

let stored_port env =
  match Git.config_value env.repo Port.setting with
  | None -> None
  | Some value -> (
      match Port.of_string value with
      | Some port -> Some port
      | None -> Error.fail (Invalid_port value))

let repository env : repository = { common_dir = Git.common_dir env.repo }

let store_port env port =
  Git.set_local_config env.repo Port.setting (Format.asprintf "%a" Port.pp port)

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
  | `Closed _ -> false
  | `Open | `Approved -> (
      match Git.resolve_branch env.repo review.branch with
      | None -> false
      | Some head when Oid.equal head (latest_revision env review.id).head ->
          false
      | Some head ->
          let base = Git.merge_base env.repo ~base:review.base head in
          let seen_at = Time.now () in
          Store.write env.store (fun tx ->
              let current = latest_in tx review.id in
              if Oid.equal current.head head then false
              else begin
                let next : revision =
                  { n = next_revision_no current.n; base; head; seen_at }
                in
                Store.Revisions.insert tx review.id next;
                Store.Events.insert tx review.id (Revision_published next.n)
                  ~author:review.author.name ~occurred_at:seen_at;
                true
              end))

(* The review, after recording a revision if its branch has moved. *)
let synced_review env rid =
  let review = find_review env rid in
  ignore (sync_revisions env review);
  review

let side_oid (side : Side.t) (rev : revision) =
  match side with `Old -> rev.base | `New -> rev.head

(* Everything published on a review, read at one moment. *)
type snapshot = {
  review : Store.Reviews.row;
  revisions : revision list;
  threads : Store.Threads.row list;
  comments : Store.Comments.row list;
  states : Store.State_changes.row list;
  batches : Store.Batches.row list;
}

let snapshot_in tx rid =
  {
    review =
      (match Store.Reviews.find tx rid with
      | Some r -> r
      | None -> Error.fail (Review_not_found rid));
    revisions = Store.Revisions.all tx rid;
    threads = Store.Threads.all tx rid;
    comments = Store.Comments.all tx rid;
    states = Store.State_changes.all tx rid;
    batches = Store.Batches.all tx rid;
  }

let snapshot env rid = Store.read env.store (fun tx -> snapshot_in tx rid)

let current path (r : Line_range.t) : anchor =
  `Current { path; line_start = r.first; line_end = r.last }

(* Follows lines from the revision a thread was started or drafted on to the
   latest, through a rename of their file. If that revision's commit is gone
   the thread is outdated: there is nothing to follow. *)
let anchors env revisions =
  let latest =
    match List.rev revisions with
    | r :: _ -> r
    | [] -> failwith "a review has at least one revision"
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
  let renames = memo (fun (from, to_) -> Git.renames env.repo ~from ~to_) in
  let hunks =
    memo (fun (from, to_, from_path, to_path) ->
        Git.diff_hunks env.repo ~from ~to_ ~from_path ~to_path)
  in
  fun ~revision ~side ~path lines ->
    let from =
      side_oid side
        (List.find
           (fun (r : revision) -> Revision_no.equal r.n revision)
           revisions)
    in
    let to_ = side_oid side latest in
    if Oid.equal from to_ then current path lines
    else if not (Git.commit_exists env.repo from) then `Outdated
    else
      let to_path =
        Option.value ~default:path (List.assoc_opt path (renames (from, to_)))
      in
      match Line_map.follow (hunks (from, to_, path, to_path)) lines with
      | Some r -> current to_path r
      | None -> `Outdated

let thread_views env (s : snapshot) =
  let rid = s.review.id in
  let valid_transitions from =
    Rules.valid_thread_transitions ~review:s.review env.actor.name ~from
  in
  let anchor = anchors env s.revisions in
  List.map
    (fun (t : Store.Threads.row) ->
      let anchor =
        anchor ~revision:t.revision ~side:t.side ~path:t.path
          { first = t.first; last = t.last }
      in
      Views.thread ~review:rid ~anchor ~valid_transitions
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

let review_view env rid =
  let row = find_review env rid in
  let s = snapshot env rid in
  Views.review row s.revisions (thread_views env s)

(* Reviews *)

let request env ?head ~title ~body ~base () =
  let branch =
    match head with Some b -> b | None -> Git.current_branch env.repo
  in
  let head =
    match Git.resolve_branch env.repo branch with
    | Some h -> h
    | None -> Error.fail (Branch_not_found branch)
  in
  let fork = Git.merge_base env.repo ~base head in
  let now = Time.now () in
  let rid =
    act env (fun tx ->
        Option.iter
          (fun existing -> Error.fail (Open_review_exists (branch, existing)))
          (Store.Reviews.live_on_branch tx branch);
        let rid =
          Store.Reviews.insert tx ~title ~body ~author:env.actor.name ~branch
            ~base ~created_at:now
        in
        let first : revision =
          { n = Revision_no.of_int 1; base = fork; head; seen_at = now }
        in
        Store.Revisions.insert tx rid first;
        Store.Events.insert tx rid (Revision_published first.n)
          ~author:env.actor.name ~occurred_at:now;
        rid)
  in
  review_view env rid

let list env state =
  List.map
    (fun (row : Store.Reviews.row) ->
      ignore (sync_revisions env row);
      let s = snapshot env row.id in
      Views.summary row s.revisions (thread_views env s))
    (Store.read env.store (fun tx -> Store.Reviews.list tx state))

let show env rid =
  let row = synced_review env rid in
  let s = snapshot env rid in
  Views.detail
    ~verdicts:(Rules.verdicts ~review:row env.actor.name)
    ~valid_transitions:(Rules.valid_review_transitions row)
    row s.revisions (thread_views env s) (batch_views s)

let thread env rid tn =
  ignore (synced_review env rid);
  match
    List.find_opt
      (fun (t : thread) -> Thread_no.equal t.n tn)
      (thread_views env (snapshot env rid))
  with
  | Some t -> t
  | None -> Error.fail (Thread_not_found (rid, tn))

let threads env rid state =
  ignore (synced_review env rid);
  let all = thread_views env (snapshot env rid) in
  match state with
  | None -> all
  | Some st -> List.filter (fun (t : thread) -> t.state = st) all

let close env rid =
  let review = synced_review env rid in
  Rules.require_live review;
  let at = Time.now () in
  act env (fun tx ->
      Store.Reviews.close tx rid { by = env.actor; at };
      Store.Events.insert tx rid Review_closed ~author:env.actor.name
        ~occurred_at:at);
  review_view env rid

(* Drafts *)

let entry_view env rid =
  let revisions = Store.read env.store (fun tx -> Store.Revisions.all tx rid) in
  Views.draft_entry ~anchor:(anchors env revisions)

let draft_view env rid entries : draft =
  let view = entry_view env rid in
  { review = rid; author = env.actor; entries = List.map view entries }

let draft env rid =
  ignore (synced_review env rid);
  draft_view env rid
    (Store.read env.store (fun tx ->
         Store.Drafts.list tx rid ~author:env.actor.name))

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

type entry =
  [ `Start_thread of New_thread.t
  | `Reply of reply
  | `Set_state of state_change ]

(* The state a change is checked against: the thread's once the actor's draft
   is applied, or its published one. *)
type starting_from = After_draft | Published

let quoted_lines env rid (nt : New_thread.t) =
  let oid = side_oid nt.side (latest_revision env rid) in
  match Git.file_lines env.repo oid nt.path with
  | Some lines -> Rules.quote nt.lines ~path:nt.path lines
  | None -> Error.fail (Path_not_in_revision (nt.path, oid))

(* The state a thread will be in once the actor's draft is applied. *)
let drafted_state tx rid tn ~author =
  List.fold_left
    (fun state (e : Store.Drafts.row) ->
      match e.action with
      | `Set_state c when Thread_no.equal c.thread tn -> c.state
      | `Set_state _ | `Start_thread _ | `Reply _ -> state)
    (Store.State_changes.current tx rid tn)
    (Store.Drafts.list tx rid ~author)

let require_change_role env review (c : state_change) =
  Rules.require_role
    (Rules.transition_role c.state)
    (Rules.transition_action c.state)
    ~review env.actor.name

(* What an entry is stored as, with the lines a new thread quotes. *)
let action_of env rid : entry -> Store.Drafts.action = function
  | `Start_thread thread ->
      `Start_thread { thread; quoted = quoted_lines env rid thread }
  | (`Reply _ | `Set_state _) as action -> action

let require_change tx env rid (c : state_change) ~starting_from =
  require_thread tx rid c.thread;
  let from =
    match starting_from with
    | After_draft -> drafted_state tx rid c.thread ~author:env.actor.name
    | Published -> Store.State_changes.current tx rid c.thread
  in
  Rules.require_transition c.thread ~from ~to_:c.state

let require_entry tx env rid ~starting_from : Store.Drafts.action -> unit =
  function
  | `Start_thread _ -> ()
  | `Reply r -> require_thread tx rid r.thread
  | `Set_state c -> require_change tx env rid c ~starting_from

(* Check an entry and write it to the actor's draft in one transaction, which
   [f] continues with the entry and the latest revision. *)
let write_entry env rid (entry : entry) ~starting_from ~at f =
  let review = find_review env rid in
  (match entry with
  | `Set_state c -> require_change_role env review c
  | `Start_thread _ | `Reply _ -> ());
  let action = action_of env rid entry in
  Rules.require_live (synced_review env rid);
  let latest = latest_revision env rid in
  act env (fun tx ->
      require_entry tx env rid ~starting_from action;
      let author = env.actor.name in
      let id =
        Store.Drafts.insert tx rid ~author ~revision:latest.n ~drafted_at:at
          action
      in
      f tx latest (find_entry tx rid ~author id))

let add env rid entry =
  entry_view env rid
    (write_entry env rid entry ~starting_from:After_draft ~at:(Time.now ())
       (fun _ _ e -> e))

let comment env rid nt = add env rid (`Start_thread nt)

let reply env rid thread ~body ~suggestion =
  add env rid (`Reply { thread; body; suggestion })

let set_state env rid thread state ~body =
  add env rid (`Set_state { thread; state; body })

let edit env rid id ~body =
  Rules.require_live (find_review env rid);
  entry_view env rid
    (act env (fun tx ->
         let author = env.actor.name in
         if not (Store.Drafts.set_body tx rid ~author id body) then
           Error.fail (Draft_entry_not_found (rid, id));
         find_entry tx rid ~author id))

let discard env rid id =
  ignore (find_review env rid);
  draft_view env rid
    (Store.write env.store (fun tx ->
         let author = env.actor.name in
         if not (Store.Drafts.delete tx rid ~author id) then
           Error.fail (Draft_entry_not_found (rid, id));
         Store.Drafts.list tx rid ~author))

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
      revision = e.revision;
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
          ~state:c.state ~revision:e.revision ~batch:a.bn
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

(* Record a batch and its event; what to apply its entries with. *)
let insert_batch tx env rid (latest : revision) verdict ~body ~submitted_at =
  let bn = Store.Batches.next_no tx rid in
  Store.Batches.insert tx rid
    {
      n = bn;
      author = env.actor;
      verdict;
      body;
      revision = latest.n;
      submitted_at;
    };
  Store.Events.insert tx rid (Batch_published bn) ~author:env.actor.name
    ~occurred_at:submitted_at;
  { tx; rid; author = env.actor; bn; submitted_at }

let batch_view env rid bn =
  List.find
    (fun (b : batch) -> Batch_no.equal b.n bn)
    (batch_views (snapshot env rid))

(* The entry was checked in the transaction it is applied in, so nothing can
   have overtaken it. *)
let apply_checked a (e : Store.Drafts.row) =
  match apply_entry a e with
  | None -> ()
  | Some c ->
      Format.kasprintf failwith
        "a change to thread %a conflicts in the transaction that checked it"
        Thread_no.pp c.thread

let publish env rid entry =
  let submitted_at = Time.now () in
  batch_view env rid
    (write_entry env rid entry ~starting_from:Published ~at:submitted_at
       (fun tx latest e ->
         let a =
           insert_batch tx env rid latest `Comment ~body:None ~submitted_at
         in
         apply_checked a e;
         if not (Store.Drafts.delete tx rid ~author:env.actor.name e.id) then
           Format.kasprintf failwith "entry %a went while it was published"
             Draft_entry_id.pp e.id;
         a.bn))

let submit env rid verdict ~body =
  let review = synced_review env rid in
  Rules.require_live review;
  Option.iter
    (fun action -> Rules.require_role As_reviewer action ~review env.actor.name)
    (Rules.verdict_action verdict);
  let latest = latest_revision env rid in
  let submitted_at = Time.now () in
  let bn, conflicts =
    act env (fun tx ->
        let entries = Store.Drafts.list tx rid ~author:env.actor.name in
        Rules.require_submittable rid ~entries:(List.length entries) ~body
          verdict;
        let a = insert_batch tx env rid latest verdict ~body ~submitted_at in
        let conflicts = List.filter_map (apply_entry a) entries in
        Store.Drafts.clear tx rid ~author:env.actor.name;
        Option.iter
          (Store.Reviews.set_state tx rid)
          (Rules.verdict_state verdict);
        (a.bn, conflicts))
  in
  ({ batch = batch_view env rid bn; conflicts } : submitted)

(* Viewed files *)

let viewed_file (r : Store.Viewed_files.row) : viewed_file =
  { path = r.path; blobs = r.blobs }

let viewed_in env rid : viewed_files =
  {
    review = rid;
    files =
      List.map viewed_file
        (Store.read env.store (fun tx ->
             Store.Viewed_files.all tx rid ~viewer:env.actor.name));
  }

let viewed env rid =
  ignore (find_review env rid);
  viewed_in env rid

let mark_viewed env rid (f : viewed_file) =
  ignore (find_review env rid);
  let viewed_at = Time.now () in
  act env (fun tx ->
      Store.Viewed_files.set tx rid ~viewer:env.actor.name
        { path = f.path; blobs = f.blobs; viewed_at });
  viewed_in env rid

let unmark_viewed env rid path =
  ignore (find_review env rid);
  act env (fun tx ->
      Store.Viewed_files.delete tx rid ~viewer:env.actor.name path);
  viewed_in env rid

(* Events *)

let closure (review : Store.Reviews.row) =
  match review.state with
  | `Closed c -> c
  | `Open | `Approved ->
      Format.kasprintf failwith "review %a has a closed event but is %a"
        Review_id.pp review.id Review_state.pp review.state

let event_view (review : Store.Reviews.row) revisions threads batches
    (e : Store.Events.row) : event =
  let rid = review.id in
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
  | Review_closed ->
      `Closed ({ review = rid; closed = closure review } : closed_event)

(* Turns a review's event rows into what callers see, from one snapshot. *)
let events_of env (s : snapshot) =
  event_view s.review s.revisions (thread_views env s) (batch_views s)

let event_viewer env rid = events_of env (snapshot env rid)

let events_since env after ~limit =
  if limit < 1 then
    Format.kasprintf invalid_arg "events_since: limit %d is below 1" limit;
  let rows =
    Store.read env.store (fun tx -> Store.Events.since tx after ~limit)
  in
  let reviews =
    List.fold_left
      (fun acc (r : Store.Events.row) ->
        if List.exists (fun (rid, _) -> Review_id.equal rid r.review) acc then
          acc
        else (r.review, event_viewer env r.review) :: acc)
      [] rows
  in
  let logged (r : Store.Events.row) : logged_event =
    let _, view =
      List.find (fun (rid, _) -> Review_id.equal rid r.review) reviews
    in
    { seq = r.seq; event = view r }
  in
  let as_of = match List.rev rows with last :: _ -> last.seq | [] -> after in
  ({ events = List.map logged rows; as_of } : event_page)

let latest_event env : event_page =
  { events = []; as_of = Store.read env.store Store.Events.latest }

let sync_reviews env =
  List.iter
    (fun row -> ignore (sync_revisions env row))
    (Store.read env.store (fun tx -> Store.Reviews.list tx None))

let pending_events env rid =
  ignore (synced_review env rid);
  let rows, last, s =
    Store.read env.store (fun tx ->
        let from = Store.Cursors.get tx rid env.actor.name in
        ( Store.Events.after tx rid ~viewer:env.actor.name from,
          Store.Events.last_seq tx rid,
          snapshot_in tx rid ))
  in
  let events = List.map (events_of env s) rows in
  Store.write env.store (fun tx -> Store.Cursors.set tx rid env.actor.name last);
  events

type watch_mode = Follow | Once

let poll_seconds = 0.02
let polls_per_git_check = 50

let watch env rid mode emit =
  let finished events =
    match mode with
    | Once when events <> [] -> true
    | Once | Follow -> (
        match (find_review env rid).state with
        | `Closed _ -> true
        | `Open | `Approved -> false)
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
