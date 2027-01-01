open Model
open Types

type outcome = Indexed | Failed of problem

(* A commit the command is running on. *)
type running = { commit : Oid.t; at : index_checkout; started_at : Time.t }

type t = {
  session : Session.t;
  log_path : Path.t;
  settled : (Oid.t, outcome) Hashtbl.t;
      (** The commits that won't be indexed again. *)
  mutable running : running option;
  mutable logged : running option;
      (** The one whose output is at [log_path], running or not. *)
  mutable viewed : Oid.t list;
      (** Asked for since the last check, the latest first. *)
  mutable tried : Indexes.checkout list;  (** Since the last check. *)
  mutable in_use : Oid.t list option;
      (** {!Indexes.in_use} when the unused indexes were last deleted. *)
  asked : Eio.Condition.t;  (** Someone asked for a commit. *)
  warned : (string, unit) Hashtbl.t;  (** The warnings given. *)
}

let default_poll_seconds = 2.0
let settle t commit outcome = Hashtbl.replace t.settled commit outcome

let warn_once t warning =
  if not (Hashtbl.mem t.warned warning) then begin
    Hashtbl.add t.warned warning ();
    Log.warn (fun m -> m warning [])
  end

let problem_of = function
  | Error.Error e -> { error = Some (Error.kind e); message = Error.message e }
  | e -> { error = None; message = Printexc.to_string e }

(* Runs [f], whose failure is a warning about [what]. *)
let or_warn t what f =
  match f () with
  | () -> ()
  | exception (Eio.Cancel.Cancelled _ as e) -> raise e
  | exception e ->
      warn_once t (Format.asprintf "%s: %s" what (problem_of e).message)

(* The command to run in [cx]'s working tree, if it may. *)
let allowed_command t cx =
  match Indexes.command_or ~fallback:t.session cx with
  | None -> None
  | Some found -> (
      match Indexes.permission cx found with
      | Allowed -> Some found
      | Denied _ -> None
      | Unanswered { source = _; command } ->
          warn_once t
            (Format.asprintf
               "not indexing: %a wants to run %a; run `git nit index allow` or \
                `git nit index deny`"
               Code.path Index_command.path (Code.pp Index_command.pp) command);
          None)

let create cx =
  let t =
    {
      session = cx;
      log_path =
        Path.((Repository.describe cx).common_dir / "git-nit-index.log");
      settled = Hashtbl.create 16;
      running = None;
      logged = None;
      viewed = [];
      tried = [];
      in_use = None;
      asked = Eio.Condition.create ();
      warned = Hashtbl.create 16;
    }
  in
  ignore (allowed_command t cx : Indexes.command option);
  t

let while_running t running f =
  t.running <- Some running;
  Fun.protect ~finally:(fun () -> t.running <- None) f

(* Runs [f] with the log file, emptied for what [running] prints. *)
let with_log t (stdenv : Eio_unix.Stdenv.base) running f =
  t.logged <- None;
  Fs.with_open_out (Eio.Stdenv.fs stdenv) t.log_path @@ fun log ->
  t.logged <- Some running;
  f log

let run_command t (stdenv : Eio_unix.Stdenv.base) (checkout : Indexes.checkout)
    command =
  let { commit; review = _; worktree; session = cx } : Indexes.checkout =
    checkout
  in
  let running =
    {
      commit;
      at = { worktree; command = Indexes.command_line command };
      started_at = Time.now ();
    }
  in
  match
    while_running t running @@ fun () ->
    with_log t stdenv running @@ fun log -> Indexes.run cx command ~log
  with
  | { commit; files = _; occurrences = _; errors = _ } ->
      settle t commit Indexed
  | exception Error.Error (Uncommitted_changes | Changed_while_indexing) -> ()
  | exception (Eio.Cancel.Cancelled _ as e) -> raise e
  | exception e ->
      let problem = problem_of e in
      settle t commit (Failed problem);
      let warning =
        Format.asprintf "couldn't index %a: %s; the command's output is in %a"
          (Code.pp Oid.pp_short) commit problem.message Code.path t.log_path
      in
      Log.warn (fun m -> m warning [])

let index t stdenv (checkout : Indexes.checkout) =
  match allowed_command t checkout.session with
  | None -> ()
  | Some _ when Indexes.exists checkout.session checkout.commit ->
      settle t checkout.commit Indexed
  | Some command -> run_command t stdenv checkout command

let has_checked_out commit (checkout : Indexes.checkout) =
  Oid.equal checkout.commit commit

let same_checkout (a : Indexes.checkout) (b : Indexes.checkout) =
  Oid.equal a.commit b.commit && Path.equal a.worktree b.worktree

(* The checkouts to index, those of the commits [viewed] first. *)
let wanted ~viewed (checkouts : Indexes.checkout list) =
  let viewed =
    viewed
    |> List.concat_map @@ fun commit ->
       List.filter (has_checked_out commit) checkouts
  in
  let reviewed =
    checkouts
    |> List.filter @@ fun (checkout : Indexes.checkout) ->
       Option.is_some checkout.review
  in
  viewed @ reviewed

(* Indexes the checkouts that aren't settled, except those tried already,
   looking again after each for what has been viewed meanwhile. *)
let rec index_wanted t stdenv =
  let viewed = t.viewed in
  let is_waiting (checkout : Indexes.checkout) =
    not
      (Hashtbl.mem t.settled checkout.commit
      || List.exists (same_checkout checkout) t.tried)
  in
  let checkouts = Indexes.checkouts t.session in
  match wanted ~viewed:t.viewed checkouts |> List.find_opt is_waiting with
  | Some checkout ->
      t.tried <- checkout :: t.tried;
      or_warn t (Format.asprintf "not indexing %a" Code.path checkout.worktree)
        (fun () -> index t stdenv checkout);
      index_wanted t stdenv
  | None when t.viewed == viewed -> t.viewed <- []
  | None -> index_wanted t stdenv

(* A commit whose index may be gone is indexed again if it is wanted again. *)
let forget_unused t in_use =
  t.settled
  |> Hashtbl.filter_map_inplace @@ fun commit outcome ->
     match outcome with
     | Indexed when not (List.exists (Oid.equal commit) in_use) -> None
     | Indexed | Failed _ -> Some outcome

(* Only what stops being in use leaves an index to delete. *)
let delete_unused t =
  let in_use = Indexes.in_use t.session in
  if not (Option.equal (List.equal Oid.equal) t.in_use (Some in_use)) then begin
    Indexes.delete_unused t.session;
    forget_unused t in_use;
    t.in_use <- Some in_use
  end

let rec run t stdenv ~poll_seconds =
  t.tried <- [];
  or_warn t "not deleting unused indexes" (fun () -> delete_unused t);
  or_warn t "not indexing" (fun () -> index_wanted t stdenv);
  Eio.Fiber.first
    (fun () -> Eio.Condition.await_no_mutex t.asked)
    (fun () -> Eio.Time.sleep (Eio.Stdenv.clock stdenv) poll_seconds);
  run t stdenv ~poll_seconds

(* Why the head of a checkout has no index, unless the command ran on it. *)
let checkout_state t
    ({ commit = _; review = _; worktree; session = cx } : Indexes.checkout) :
    index_state =
  match Indexes.command_or ~fallback:t.session cx with
  | None -> `No_command
  | Some found -> (
      let at = { worktree; command = Indexes.command_line found } in
      match Indexes.permission cx found with
      | Unanswered source -> `Not_allowed source
      | Denied source -> `Denied source
      | Allowed when Indexes.has_changes cx -> `Uncommitted_changes at
      | Allowed -> `Queued at)

(* The state of a commit that isn't waiting for the command, if there is one. *)
let not_waiting t commit (state : index_state) : index_state =
  if Indexes.has_command_at t.session commit then state else `No_command

let is_queued : index_state -> bool = function
  | `Queued _ -> true
  | `Indexed | `Indexed_with_errors _ | `Indexing _ | `Uncommitted_changes _
  | `Not_allowed _ | `Denied _ | `Failed _ | `Unreadable _ | `Not_checked_out _
  | `Not_followed | `No_command ->
      false

let waiting_state t ~viewed commit : index_state =
  let here =
    Indexes.checkouts t.session |> List.filter (has_checked_out commit)
  in
  match wanted ~viewed here |> List.map (checkout_state t) with
  | first :: _ as states ->
      List.find_opt is_queued states |> Option.value ~default:first
  | [] when here = [] ->
      not_waiting t commit
        (`Not_checked_out { branch = Repository.branch_at t.session commit })
  | [] -> not_waiting t commit `Not_followed

let indexing_state ({ commit = _; at; started_at } : running) : index_state =
  `Indexing { worktree = at.worktree; command = at.command; started_at }

let unindexed_state t ~viewed commit : index_state =
  match (t.running, Hashtbl.find_opt t.settled commit) with
  | Some running, _ when Oid.equal running.commit commit ->
      indexing_state running
  | _, Some (Failed problem) -> `Failed { problem; log_file = t.log_path }
  | _, (Some Indexed | None) -> (
      match waiting_state t ~viewed commit with
      | state -> state
      | exception (Error.Error _ as e) -> `Unreadable (problem_of e))

let state_with t ~viewed commit : index_state =
  if not (Indexes.exists t.session commit) then unindexed_state t ~viewed commit
  else
    match Indexes.errors t.session commit with
    | None -> `Indexed
    | Some errors -> `Indexed_with_errors errors

let state t commit =
  Repository.require_commit t.session commit;
  state_with t ~viewed:t.viewed commit

let is_run run = function Some other -> other == run | None -> false

(* How often a log is checked for more once all of it has been read. *)
let log_poll_seconds = 0.1

(* The output of a run, which ends when the run has, or when another run
   replaces it. *)
module Log_source = struct
  type nonrec t = {
    auto_index : t;
    run : running;
    file : Eio.File.ro_ty Eio.Resource.t;
  }

  let read_methods = []

  (* Whether the run has ended is read before the file, so that nothing it
     printed is missed. *)
  let rec single_read ({ auto_index; run; file } as t) buffer =
    let ended = not (is_run run auto_index.running) in
    let is_replaced () = not (is_run run auto_index.logged) in
    match Eio.Flow.single_read file buffer with
    | _ when is_replaced () -> raise End_of_file
    | length -> length
    | exception End_of_file when not (ended || is_replaced ()) ->
        let stdenv = Context.stdenv auto_index.session in
        Eio.Time.sleep (Eio.Stdenv.clock stdenv) log_poll_seconds;
        single_read t buffer
end

let log_source =
  let handler = Eio.Flow.Pi.source (module Log_source) in
  fun auto_index run file ->
    Eio.Resource.T ({ Log_source.auto_index; run; file }, handler)

let read_log t run f =
  let fs = Eio.Stdenv.fs (Context.stdenv t.session) in
  Fs.with_open_in fs t.log_path @@ fun file -> f (log_source t run file)

let log t commit =
  Repository.require_commit t.session commit;
  match t.logged with
  | Some run when Oid.equal run.commit commit -> read_log t run
  | Some _ | None -> Error.fail (No_index_log commit)

let ask t commit =
  t.viewed <-
    commit :: List.filter (fun other -> not (Oid.equal commit other)) t.viewed;
  Eio.Condition.broadcast t.asked

let view t commit =
  Repository.require_commit t.session commit;
  if not (Hashtbl.mem t.settled commit) then ask t commit;
  state_with t ~viewed:t.viewed commit

let forget_failure t commit =
  match Hashtbl.find_opt t.settled commit with
  | Some (Failed _) ->
      Hashtbl.remove t.settled commit;
      t.tried <-
        List.filter
          (fun checkout -> not (has_checked_out commit checkout))
          t.tried
  | Some Indexed | None -> ()

let retry t commit =
  Repository.require_commit t.session commit;
  forget_failure t commit;
  view t commit
