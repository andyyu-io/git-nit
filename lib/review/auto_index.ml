open Model
open Types

type outcome = Indexed | Failed of problem

(* A commit the command is running on. *)
type running = { commit : Oid.t; at : index_checkout }

type t = {
  env : Core.env;
  log_file : string;
  settled : (Oid.t, outcome) Hashtbl.t;
      (** The commits that won't be indexed again. *)
  mutable running : running option;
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

(* The command to run in [env]'s working tree, if it may. *)
let allowed_command t env =
  match Core.index_command_or ~fallback:t.env env with
  | None -> None
  | Some { source = _; command } -> (
      match Core.index_approved env command with
      | Some true -> Some command
      | Some false -> None
      | None ->
          warn_once t
            (Format.asprintf
               "not indexing: %a wants to run %a; run `git nit allow` or `git \
                nit deny`"
               Code.string Index_command.file (Code.pp Index_command.pp) command);
          None)

let create env =
  let t =
    {
      env;
      log_file =
        Filename.concat (Core.repository env).common_dir "git-nit-index.log";
      settled = Hashtbl.create 16;
      running = None;
      warned = Hashtbl.create 16;
    }
  in
  ignore (allowed_command t env : Index_command.t option);
  t

let while_running t running f =
  t.running <- Some running;
  Fun.protect ~finally:(fun () -> t.running <- None) f

let run_command t (stdenv : Eio_unix.Stdenv.base) (checkout : Core.checkout)
    command =
  let { commit; worktree; env } : Core.checkout = checkout in
  match
    while_running t
      { commit; at = { worktree; command } }
      (fun () ->
        Eio.Path.with_open_out ~create:(`Or_truncate 0o644)
          Eio.Path.(Eio.Stdenv.fs stdenv / t.log_file)
          (fun log -> Core.index env command ~log))
  with
  | { commit; files = _; occurrences = _ } -> settle t commit Indexed
  | exception Error.Error (Uncommitted_changes | Changed_while_indexing) -> ()
  | exception (Eio.Cancel.Cancelled _ as e) -> raise e
  | exception e ->
      let problem = problem_of e in
      settle t commit (Failed problem);
      warn_once t
        (Format.asprintf "couldn't index %a: %s; the command's output is in %a"
           (Code.pp Oid.pp_short) commit problem.message Code.string t.log_file)

let index t stdenv (checkout : Core.checkout) =
  if not (Hashtbl.mem t.settled checkout.commit) then
    match allowed_command t checkout.env with
    | None -> ()
    | Some _ when Core.has_index checkout.env checkout.commit ->
        settle t checkout.commit Indexed
    | Some command -> run_command t stdenv checkout command

let index_all t stdenv =
  List.iter
    (fun (checkout : Core.checkout) ->
      or_warn t
        (Format.asprintf "not indexing %a" Code.string checkout.worktree)
        (fun () -> index t stdenv checkout))
    (Core.review_checkouts t.env)

let rec run t stdenv ~poll_seconds =
  or_warn t "not indexing" (fun () -> index_all t stdenv);
  Eio.Time.sleep (Eio.Stdenv.clock stdenv) poll_seconds;
  run t stdenv ~poll_seconds

(* Why the head of a checkout has no index, unless the command ran on it. *)
let checkout_state t ({ commit = _; worktree; env } : Core.checkout) :
    index_state =
  match Core.index_command_or ~fallback:t.env env with
  | None -> `No_command
  | Some ({ source = _; command } as found) -> (
      let at = { worktree; command } in
      match Core.index_approved env command with
      | None -> `Not_allowed found
      | Some false -> `Denied found
      | Some true when Core.has_changes env -> `Uncommitted_changes at
      | Some true -> `Queued at)

let elsewhere_state t commit : index_state =
  match Core.index_command_at t.env commit with
  | None -> `No_command
  | Some _ -> (
      match Core.live_branch_at t.env commit with
      | Some branch -> `Not_checked_out branch
      | None -> `Not_followed)

let waiting_state t commit : index_state =
  let is_here (checkout : Core.checkout) = Oid.equal checkout.commit commit in
  match
    match List.find_opt is_here (Core.review_checkouts t.env) with
    | Some checkout -> checkout_state t checkout
    | None -> elsewhere_state t commit
  with
  | state -> state
  | exception (Error.Error _ as e) -> `Unreadable (problem_of e)

let unindexed_state t commit : index_state =
  match (t.running, Hashtbl.find_opt t.settled commit) with
  | Some running, _ when Oid.equal running.commit commit -> `Indexing running.at
  | _, Some (Failed problem) -> `Failed { problem; log_file = t.log_file }
  | _, (Some Indexed | None) -> waiting_state t commit

let state t commit : index_state =
  Core.require_commit t.env commit;
  if Core.has_index t.env commit then `Indexed else unindexed_state t commit
