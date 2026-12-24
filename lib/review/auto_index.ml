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
  asked : Eio.Condition.t;  (** Someone asked for a commit. *)
  warned : (string, unit) Hashtbl.t;  (** The warnings given. *)
}

let default_poll_seconds = 2.0
let settle t commit outcome = Hashtbl.replace t.settled commit outcome

let warn_once t warning =
  if not (Hashtbl.mem t.warned warning) then begin
    Hashtbl.add t.warned warning ();
    Log.warn (fun m -> m "%s" warning)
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

(* The command to run in [session]'s working tree, if it may. *)
let allowed_command t session =
  match Indexes.command_or ~fallback:t.session session with
  | None -> None
  | Some found -> (
      match Indexes.permission session found with
      | Allowed -> Some found
      | Denied _ -> None
      | Unanswered { source = _; command } ->
          warn_once t
            (Format.asprintf
               "not indexing: %a wants to run %a; run `git nit index allow` or \
                `git nit index deny`"
               Code.path Index_command.path (Code.pp Index_command.pp) command);
          None)

let create session =
  let t =
    {
      session;
      log_path =
        Path.((Repository.describe session).common_dir / "git-nit-index.log");
      settled = Hashtbl.create 16;
      running = None;
      logged = None;
      viewed = [];
      asked = Eio.Condition.create ();
      warned = Hashtbl.create 16;
    }
  in
  ignore (allowed_command t session : Indexes.command option);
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
  let { commit; review = _; worktree; session } : Indexes.checkout = checkout in
  let running =
    {
      commit;
      at = { worktree; command = Indexes.command_line command };
      started_at = Time.now ();
    }
  in
  match
    while_running t running @@ fun () ->
    with_log t stdenv running @@ fun log -> Indexes.run session command ~log
  with
  | { commit; files = _; occurrences = _ } -> settle t commit Indexed
  | exception Error.Error (Uncommitted_changes | Changed_while_indexing) -> ()
  | exception (Eio.Cancel.Cancelled _ as e) -> raise e
  | exception e ->
      let problem = problem_of e in
      settle t commit (Failed problem);
      warn_once t
        (Format.asprintf "couldn't index %a: %s; the command's output is in %a"
           (Code.pp Oid.pp_short) commit problem.message Code.path t.log_path)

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
    List.concat_map
      (fun commit -> List.filter (has_checked_out commit) checkouts)
      viewed
  in
  let reviewed =
    List.filter
      (fun (checkout : Indexes.checkout) -> Option.is_some checkout.review)
      checkouts
  in
  viewed @ reviewed

(* Indexes the checkouts that aren't settled, except those [tried] already,
   looking again after each for what has been viewed meanwhile. *)
let rec index_wanted t stdenv ~tried =
  let viewed = t.viewed in
  let is_waiting (checkout : Indexes.checkout) =
    not
      (Hashtbl.mem t.settled checkout.commit
      || List.exists (same_checkout checkout) tried)
  in
  let checkouts = Indexes.checkouts t.session in
  match List.find_opt is_waiting (wanted ~viewed:t.viewed checkouts) with
  | Some checkout ->
      or_warn t (Format.asprintf "not indexing %a" Code.path checkout.worktree)
        (fun () -> index t stdenv checkout);
      index_wanted t stdenv ~tried:(checkout :: tried)
  | None when t.viewed == viewed -> t.viewed <- []
  | None -> index_wanted t stdenv ~tried

let rec run t stdenv ~poll_seconds =
  or_warn t "not indexing" (fun () -> index_wanted t stdenv ~tried:[]);
  Eio.Fiber.first
    (fun () -> Eio.Condition.await_no_mutex t.asked)
    (fun () -> Eio.Time.sleep (Eio.Stdenv.clock stdenv) poll_seconds);
  run t stdenv ~poll_seconds

(* Why the head of a checkout has no index, unless the command ran on it. *)
let checkout_state t
    ({ commit = _; review = _; worktree; session } : Indexes.checkout) :
    index_state =
  match Indexes.command_or ~fallback:t.session session with
  | None -> `No_command
  | Some found -> (
      let at = { worktree; command = Indexes.command_line found } in
      match Indexes.permission session found with
      | Unanswered source -> `Not_allowed source
      | Denied source -> `Denied source
      | Allowed when Indexes.has_changes session -> `Uncommitted_changes at
      | Allowed -> `Queued at)

(* The state of a commit that isn't waiting for the command, if there is one. *)
let not_waiting t commit (state : index_state) : index_state =
  if Indexes.has_command_at t.session commit then state else `No_command

let is_queued : index_state -> bool = function
  | `Queued _ -> true
  | `Indexed | `Indexing _ | `Uncommitted_changes _ | `Not_allowed _ | `Denied _
  | `Failed _ | `Unreadable _ | `Not_checked_out _ | `Not_followed | `No_command
    ->
      false

let waiting_state t ~viewed commit : index_state =
  let here =
    List.filter (has_checked_out commit) (Indexes.checkouts t.session)
  in
  match List.map (checkout_state t) (wanted ~viewed here) with
  | first :: _ as states ->
      Option.value (List.find_opt is_queued states) ~default:first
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
  if Indexes.exists t.session commit then `Indexed
  else unindexed_state t ~viewed commit

let state t commit =
  Repository.require_commit t.session commit;
  state_with t ~viewed:t.viewed commit

let is_run run = function Some other -> other == run | None -> false
let log_buffer_bytes = 64 * 1024

(* How often a log is checked for more once all of it has been read. *)
let log_poll_seconds = 0.1

(* Whether the run has ended is read before the file, so that nothing it printed
   is missed. The file is another run's once [t.logged] is. *)
let send_log t run send =
  let stdenv = Context.stdenv t.session in
  Fs.with_open_in (Eio.Stdenv.fs stdenv) t.log_path @@ fun file ->
  let buffer = Cstruct.create log_buffer_bytes in
  let rec go () =
    let ended = not (is_run run t.running) in
    match Eio.Flow.single_read file buffer with
    | length ->
        if is_run run t.logged then begin
          send (Cstruct.sub buffer 0 length);
          go ()
        end
    | exception End_of_file ->
        if (not ended) && is_run run t.logged then begin
          Eio.Time.sleep (Eio.Stdenv.clock stdenv) log_poll_seconds;
          go ()
        end
  in
  go ()

let log t commit =
  Repository.require_commit t.session commit;
  match t.logged with
  | Some run when Oid.equal run.commit commit -> send_log t run
  | Some _ | None -> Error.fail (No_index_log commit)

let ask t commit =
  t.viewed <-
    commit :: List.filter (fun other -> not (Oid.equal commit other)) t.viewed;
  Eio.Condition.broadcast t.asked

let view t commit =
  Repository.require_commit t.session commit;
  if not (Hashtbl.mem t.settled commit) then ask t commit;
  state_with t ~viewed:t.viewed commit
