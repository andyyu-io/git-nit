(* What git-nit needs of a site that hosts pull requests. *)

open Model
open Types

type proc = Eio_unix.Process.mgr_ty Eio.Resource.t

type details = {
  pull_request : pull_request;
  repository : Repository_path.t;  (** The one it would merge into. *)
  title : string;
  body : string;
  author : author;  (** By their name on the forge. *)
  base : string;  (** The branch it would merge into. *)
}

module type S = sig
  val head_ref : int -> string
  (** The ref, in the repository it would merge into, of a pull request's head.
  *)

  val pull_request : proc -> dir:Path.t -> int -> details
  (** Ask the forge for a pull request, by its number in the repository that
      [dir] is a clone of. *)
end

(* What a forge's own command prints when run in [dir]: it holds the
   credentials, and has no flag for the directory to run in. *)
let run_in (proc : proc) ~dir command =
  let o =
    Command.run proc
      ("sh" :: "-c" :: {|cd "$0" && exec "$@"|} :: Path.to_string dir :: command)
  in
  match o.code with
  | Some 0 -> o.out
  | Some _ | None -> Error.fail (Forge_command_failed (command, o.err))
