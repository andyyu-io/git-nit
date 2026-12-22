open Model
open Storage
open Types

type env = {
  repo : Git.repo;
  store : Store.t;
  actor : author;
  clock : float Eio.Time.clock_ty Eio.Resource.t;
  stdenv : Eio_unix.Stdenv.base;
  last_migration : Migrator.last;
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
  let database = Store.path ~common_dir:(Git.common_dir repo) in
  let store =
    Store.open_ ~sw ~stdenv:(stdenv :> Caqti_eio.stdenv) database last_migration
  in
  Log.debug (fun m ->
      m "opened the repository"
        ~tags:
          Logs.Tag.(
            empty
            |> add Log.root (Git.root repo)
            |> add Log.database database |> add Log.actor actor.name));
  Fun.protect
    ~finally:(fun () -> Store.close store)
    (fun () ->
      let clock = Eio.Stdenv.clock stdenv in
      f { repo; store; actor; clock; stdenv; last_migration })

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

(* The fields of something the actor did to a review. *)
let done_to rid env =
  Logs.Tag.(empty |> add Log.review rid |> add Log.actor env.actor.name)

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

let file env oid path =
  require_commit env oid;
  match Git.file env.repo oid path with
  | Some file -> file
  | None -> Error.fail (File_not_found (path, oid))

(* Branches *)

let default_base = "main"

(* A branch's base and where the base branch points, if it exists. *)
type base = { name : string; heads : Git.base_heads option }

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
    { name = base; heads = Git.base_heads env.repo base } )

let comparison env base (head : Oid.t) : branch_comparison option =
  Option.map
    (fun heads ->
      {
        base = base.name;
        ahead = Git.count_ahead env.repo heads head;
        behind = Git.count_behind env.repo heads head;
      })
    base.heads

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
    commits = Option.map (fun heads -> Git.ahead env.repo heads head) base.heads;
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
  Git.set_local_config env.repo Port.setting (Format.asprintf "%a" Port.pp port);
  Log.info (fun m ->
      m "stored the port in git config"
        ~tags:Logs.Tag.(empty |> add Log.port port))

let index_command env =
  Git.config_value ~source:(File Index_command.file) env.repo
    Index_command.setting

let index_command_at env commit =
  Option.bind (Git.file env.repo commit Index_command.file)
    (fun (file : file_version) ->
      Git.config_value ~source:(Blob file.blob) env.repo Index_command.setting)

let index_approved env command =
  match Git.config_value env.repo (Index_command.approved_setting command) with
  | None -> None
  | Some "y" -> Some true
  | Some "n" -> Some false
  | Some value -> Error.fail (Invalid_index_approval (command, value))

let approve_index_command env ~approved =
  match index_command env with
  | None -> Error.fail No_index_command
  | Some command ->
      Git.set_local_config env.repo
        (Index_command.approved_setting command)
        (if approved then "y" else "n");
      Log.info (fun m ->
          m "%s the index command"
            (if approved then "allowed" else "denied")
            ~tags:Logs.Tag.(empty |> add Log.command command));
      command

let allowed_index_command env =
  match index_command env with
  | None -> Error.fail No_index_command
  | Some command -> (
      match index_approved env command with
      | Some true -> command
      | Some false | None -> Error.fail (Index_command_not_allowed command))

let with_temp_dir env f =
  let name = Filename.temp_dir "git-nit-index" "" in
  let dir = Eio.Path.(Eio.Stdenv.fs env.stdenv / name) in
  Fun.protect
    ~finally:(fun () ->
      Eio.Cancel.protect (fun () -> Eio.Path.rmtree ~missing_ok:true dir))
    (fun () -> f name dir)

let run_index_command env command ~out_dir ~log =
  let variable = Format.asprintf "%s=" Index_command.out_dir_variable in
  let inherited =
    List.filter
      (fun entry -> not (String.starts_with ~prefix:variable entry))
      (Array.to_list (Unix.environment ()))
  in
  match
    Command.run env.stdenv ~cwd:(Git.root env.repo)
      ~env:
        (Array.of_list (Format.asprintf "%s%s" variable out_dir :: inherited))
      ~output:log command
  with
  | `Exited 0 -> ()
  | `Exited code -> Error.fail (Index_command_failed (command, Exited code))
  | `Signaled signal ->
      Error.fail (Index_command_failed (command, Signaled signal))

(* The documents of every SCIP file in a directory. *)
let read_scip_files env command dir =
  let names =
    List.filter
      (fun name ->
        Filename.check_suffix name ".scip" && Eio.Path.(is_file (dir / name)))
      (Eio.Path.read_dir dir)
  in
  if names = [] then Error.fail (No_scip_files command);
  let root = Git.root env.repo in
  let tracked = Hashtbl.create 1024 in
  List.iter
    (fun path -> Hashtbl.replace tracked path ())
    (Git.tracked_files env.repo);
  let load path = Eio.Path.(load (Eio.Stdenv.fs env.stdenv / root / path)) in
  List.concat_map
    (fun name ->
      Scip_reader.read ~root ~tracked:(Hashtbl.mem tracked) ~load ~name
        (Eio.Path.load Eio.Path.(dir / name)))
    names

let with_index_store env f =
  Eio.Switch.run @@ fun sw ->
  let store =
    Index_store.open_ ~sw
      ~stdenv:(env.stdenv :> Caqti_eio.stdenv)
      (Index_store.path ~common_dir:(Git.common_dir env.repo))
      env.last_migration
  in
  Fun.protect ~finally:(fun () -> Index_store.close store) (fun () -> f store)

type indexed = { commit : Oid.t; files : int; occurrences : int }

let indexed commit (documents : Index_store.document list) =
  let paths = List.map (fun (d : Index_store.document) -> d.path) documents in
  {
    commit;
    files = List.length (List.sort_uniq String.compare paths);
    occurrences =
      List.fold_left
        (fun total (d : Index_store.document) ->
          total + List.length d.occurrences)
        0 documents;
  }

let index env ~log =
  let command = allowed_index_command env in
  let commit = Git.head env.repo in
  if Git.has_changes env.repo then Error.fail Uncommitted_changes;
  let documents =
    with_temp_dir env (fun out_dir dir ->
        run_index_command env command ~out_dir ~log;
        read_scip_files env command dir)
  in
  if Git.has_changes env.repo || not (Oid.equal commit (Git.head env.repo)) then
    Error.fail Changed_while_indexing;
  with_index_store env (fun store -> Index_store.replace store commit documents);
  let indexed = indexed commit documents in
  Log.info (fun m ->
      m "indexed a commit"
        ~tags:
          Logs.Tag.(
            empty |> add Log.commit commit
            |> add Log.files indexed.files
            |> add Log.occurrences indexed.occurrences));
  indexed

let has_index env commit =
  with_index_store env (fun store ->
      Index_store.read store (fun tx ->
          Option.is_some (Index_store.find tx commit)))

type checkout = { commit : Oid.t; worktree : string; env : env }

let review_checkouts env =
  let checkouts = Git.checkouts env.repo in
  Store.read env.store (fun tx ->
      List.filter_map
        (fun ({ branch; repo } : Git.checkout) ->
          Option.map
            (fun (_ : Review_id.t) ->
              {
                commit = branch.head;
                worktree = Git.root repo;
                env = { env with repo };
              })
            (Store.Reviews.live_on_branch tx branch.name))
        checkouts)

let has_changes env = Git.has_changes env.repo

let live_branch_at env commit =
  let heads = Git.branches env.repo in
  Store.read env.store (fun tx ->
      List.find_map
        (fun ({ name; head } : Git.branch_head) ->
          if Oid.equal head commit then
            Option.map
              (fun (_ : Review_id.t) -> name)
              (Store.Reviews.live_on_branch tx name)
          else None)
        heads)

(* Looks in a commit's index, which it must have. *)
let in_index env commit look =
  with_index_store env (fun store ->
      Index_store.read store (fun tx ->
          match Index_store.find tx commit with
          | Some index -> look tx index
          | None -> Error.fail (Commit_not_indexed commit)))

let locate env commit query ~path position =
  in_index env commit (fun tx index ->
      Navigation.locate tx index query ~path position)

let names env commit ~path =
  in_index env commit (fun tx index -> Navigation.names tx index ~path)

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

(* Record [head] as the review's next revision, unless another process has. *)
let record_revision env (review : Store.Reviews.row) head =
  let base = Git.merge_base env.repo ~base:review.base head in
  let seen_at = Time.now () in
  let recorded =
    Store.write env.store (fun tx ->
        let current = latest_in tx review.id in
        if Oid.equal current.head head then None
        else begin
          let next : revision =
            { n = next_revision_no current.n; base; head; seen_at }
          in
          Store.Revisions.insert tx review.id next;
          Store.Events.insert tx review.id (Revision_published next.n)
            ~author:review.author.name ~occurred_at:seen_at;
          Some next
        end)
  in
  Option.iter
    (fun (next : revision) ->
      Log.info (fun m ->
          m "recorded a new revision"
            ~tags:
              Logs.Tag.(
                empty |> add Log.review review.id
                |> add Log.branch review.branch
                |> add Log.revision next.n |> add Log.head head)))
    recorded;
  Option.is_some recorded

(* Record a new revision if the review's branch has moved; whether it did. *)
let sync_revisions env (review : Store.Reviews.row) =
  match review.state with
  | `Closed _ -> false
  | `Open | `Approved -> (
      match Git.resolve_branch env.repo review.branch with
      | None -> false
      | Some head when Oid.equal head (latest_revision env review.id).head ->
          false
      | Some head -> record_revision env review head)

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
  Log.info (fun m ->
      m "requested a review"
        ~tags:
          Logs.Tag.(
            done_to rid env |> add Log.branch branch |> add Log.base base
            |> add Log.head head));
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
  Log.info (fun m -> m "closed the review" ~tags:(done_to rid env));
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

let log_drafted env rid (e : Store.Drafts.row) =
  Log.info (fun m ->
      m "%s"
        (match e.action with
        | `Start_thread _ -> "drafted a thread"
        | `Reply _ -> "drafted a reply"
        | `Set_state _ -> "drafted a state change")
        ~tags:(Logs.Tag.add Log.entry e.id (done_to rid env)))

(* Add an entry to the actor's draft, after [check] passes in the same
   transaction. *)
let add_entry env rid ?(check = fun _ -> ()) action =
  let review = synced_review env rid in
  Rules.require_live review;
  let latest = latest_revision env rid in
  let drafted_at = Time.now () in
  let entry =
    act env (fun tx ->
        check tx;
        let id =
          Store.Drafts.insert tx rid ~author:env.actor.name ~revision:latest.n
            ~drafted_at action
        in
        find_entry tx rid ~author:env.actor.name id)
  in
  log_drafted env rid entry;
  entry_view env rid entry

let quoted_lines env rid (nt : New_thread.t) =
  let oid = side_oid nt.side (latest_revision env rid) in
  match Git.file_lines env.repo oid nt.path with
  | Some lines -> Rules.quote nt.lines ~path:nt.path lines
  | None -> Error.fail (Path_not_in_revision (nt.path, oid))

let comment env rid (nt : New_thread.t) =
  ignore (find_review env rid);
  let quoted = quoted_lines env rid nt in
  add_entry env rid (`Start_thread { thread = nt; quoted })

let reply env rid tn ~body ~suggestion =
  add_entry env rid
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

let set_state env rid tn (to_ : Thread_state.t) ~body =
  let review = find_review env rid in
  Rules.require_role
    (Rules.transition_role to_)
    (Rules.transition_action to_)
    ~review env.actor.name;
  add_entry env rid
    ~check:(fun tx ->
      require_thread tx rid tn;
      let from = drafted_state tx rid tn ~author:env.actor.name in
      Rules.require_transition tn ~from ~to_)
    (`Set_state { thread = tn; state = to_; body })

let edit env rid id ~body =
  Rules.require_live (find_review env rid);
  let entry =
    act env (fun tx ->
        let author = env.actor.name in
        if not (Store.Drafts.set_body tx rid ~author id body) then
          Error.fail (Draft_entry_not_found (rid, id));
        find_entry tx rid ~author id)
  in
  Log.info (fun m ->
      m "edited a draft entry"
        ~tags:(Logs.Tag.add Log.entry id (done_to rid env)));
  entry_view env rid entry

let discard env rid id =
  ignore (find_review env rid);
  let left =
    Store.write env.store (fun tx ->
        let author = env.actor.name in
        if not (Store.Drafts.delete tx rid ~author id) then
          Error.fail (Draft_entry_not_found (rid, id));
        Store.Drafts.list tx rid ~author)
  in
  Log.info (fun m ->
      m "discarded a draft entry"
        ~tags:(Logs.Tag.add Log.entry id (done_to rid env)));
  draft_view env rid left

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

let submit env rid verdict ~body =
  let review = synced_review env rid in
  Rules.require_live review;
  Option.iter
    (fun action -> Rules.require_role As_reviewer action ~review env.actor.name)
    (Rules.verdict_action verdict);
  let latest = latest_revision env rid in
  let submitted_at = Time.now () in
  let bn, entries, conflicts =
    act env (fun tx ->
        let entries = Store.Drafts.list tx rid ~author:env.actor.name in
        Rules.require_submittable rid ~entries:(List.length entries) ~body
          verdict;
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
        let a = { tx; rid; author = env.actor; bn; submitted_at } in
        let conflicts = List.filter_map (apply_entry a) entries in
        Store.Drafts.clear tx rid ~author:env.actor.name;
        Option.iter
          (Store.Reviews.set_state tx rid)
          (Rules.verdict_state verdict);
        Store.Events.insert tx rid (Batch_published bn) ~author:env.actor.name
          ~occurred_at:submitted_at;
        (bn, List.length entries, conflicts))
  in
  Log.info (fun m ->
      m "submitted a batch"
        ~tags:
          Logs.Tag.(
            done_to rid env |> add Log.batch bn |> add Log.verdict verdict
            |> add Log.entries entries
            |> add Log.conflicts (List.length conflicts)));
  let batch =
    List.find
      (fun (b : batch) -> Batch_no.equal b.n bn)
      (batch_views (snapshot env rid))
  in
  ({ batch; conflicts } : submitted)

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
  Log.debug (fun m ->
      m "marked a file viewed"
        ~tags:(Logs.Tag.add Log.path f.path (done_to rid env)));
  viewed_in env rid

let unmark_viewed env rid path =
  ignore (find_review env rid);
  act env (fun tx ->
      Store.Viewed_files.delete tx rid ~viewer:env.actor.name path);
  Log.debug (fun m ->
      m "unmarked a viewed file"
        ~tags:(Logs.Tag.add Log.path path (done_to rid env)));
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
      Log.debug (fun m ->
          m "read new events"
            ~tags:
              (Logs.Tag.add Log.events (List.length events) (done_to rid env)));
      List.iter emit events;
      if not (finished events) then go (Some version) (tick + 1)
    end
  in
  Log.info (fun m -> m "watching the review" ~tags:(done_to rid env));
  go None 0
