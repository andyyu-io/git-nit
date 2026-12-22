open Model
open Types

type t = {
  env : Core.env;
  log_file : string;
  settled : (Oid.t, unit) Hashtbl.t;
      (** The commits that have an index, or whose command failed. *)
  warned : (string, unit) Hashtbl.t;  (** The warnings given. *)
}

let poll_seconds = 2.0
let settle t commit = Hashtbl.replace t.settled commit ()

let warn_once t warning =
  if not (Hashtbl.mem t.warned warning) then begin
    Hashtbl.add t.warned warning ();
    Log.warn (fun m -> m "%s" warning)
  end

let pp_failure ppf = function
  | Error.Error e -> Format.pp_print_string ppf (Error.message e)
  | e -> Format.pp_print_string ppf (Printexc.to_string e)

(* Runs [f], whose failure is a warning about [what]. *)
let or_warn t what f =
  match f () with
  | () -> ()
  | exception (Eio.Cancel.Cancelled _ as e) -> raise e
  | exception e -> warn_once t (Format.asprintf "%s: %a" what pp_failure e)

let allowed t env =
  match Core.index_command env with
  | None -> false
  | Some command -> (
      match Core.index_approved env command with
      | Some approved -> approved
      | None ->
          warn_once t
            (Format.asprintf
               "not indexing: %s wants to run %a; run git nit allow or git nit \
                deny"
               Index_command.file Index_command.pp command);
          false)

let create env =
  let t =
    {
      env;
      log_file =
        Filename.concat (Core.repository env).common_dir "git-nit-index.log";
      settled = Hashtbl.create 16;
      warned = Hashtbl.create 16;
    }
  in
  ignore (allowed t env : bool);
  t

let run_command t (stdenv : Eio_unix.Stdenv.base) (checkout : Core.checkout) =
  match
    Eio.Path.with_open_out ~create:(`Or_truncate 0o644)
      Eio.Path.(Eio.Stdenv.fs stdenv / t.log_file)
      (fun log -> Core.index checkout.env ~log)
  with
  | { commit; files = _; occurrences = _ } -> settle t commit
  | exception Error.Error (Uncommitted_changes | Changed_while_indexing) -> ()
  | exception (Eio.Cancel.Cancelled _ as e) -> raise e
  | exception e ->
      settle t checkout.commit;
      warn_once t
        (Format.asprintf "couldn't index %a: %a; the command's output is in %s"
           Oid.pp_short checkout.commit pp_failure e t.log_file)

let index t stdenv (checkout : Core.checkout) =
  if (not (Hashtbl.mem t.settled checkout.commit)) && allowed t checkout.env
  then
    if Core.has_index checkout.env checkout.commit then settle t checkout.commit
    else run_command t stdenv checkout

let index_all t stdenv =
  List.iter
    (fun (checkout : Core.checkout) ->
      or_warn t (Format.asprintf "not indexing %s" checkout.worktree) (fun () ->
          index t stdenv checkout))
    (Core.review_checkouts t.env)

let rec run t stdenv =
  or_warn t "not indexing" (fun () -> index_all t stdenv);
  Eio.Time.sleep (Eio.Stdenv.clock stdenv) poll_seconds;
  run t stdenv
