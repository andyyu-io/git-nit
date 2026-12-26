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
  merged_onto : Oid.t option;
      (** Where that branch was before, if it has been merged. *)
  head : Oid.t;
}

type comment = {
  id : Comment_id.t;
  author : author;
  body : string;
  created_at : Time.t;
  review : string;  (** The id of the {!review} it was published in. *)
}

type thread = {
  commit : Oid.t;  (** The head it was started on. *)
  path : Path.t;
  side : Side.t;
  lines : Line_range.t;
  quoted : string;
  is_resolved : bool;
  first : comment;
  replies : comment list;  (** Oldest first. *)
}

type verdict = Given of Verdict.t | Dismissed

type review = {
  id : string;
  author : author;
  verdict : verdict;
  body : string option;
  commit : Oid.t option;  (** The head it was submitted on, if any. *)
  submitted_at : Time.t;
}

type contents = {
  details : details;
  state : Review_state.t;
  reviews : review list;
      (** With one of its own for each comment that the forge gives no review,
          such as one on the pull request as a whole. Oldest first. *)
  threads : thread list;  (** Oldest first. *)
}

module type S = sig
  val head_ref : int -> string
  (** The ref, in the repository it would merge into, of a pull request's head.
  *)

  val fetch : proc -> dir:Path.t -> int -> Yojson.Safe.t
  (** Ask the forge for a pull request and all that is published on it, by its
      number in the repository that [dir] is a clone of. The same twice if
      nothing changed. *)

  val format : string
  (** Names what {!fetch} asks for, so that a copy kept from before that changed
      isn't read. *)

  val contents : Yojson.Safe.t -> contents
  (** What {!fetch} gave, without anything only the person asking can see. *)
end

(* What a forge's own command prints when run in [dir]: it holds the
   credentials, and has no flag for the directory to run in. [shown] is the
   command as a failure names it, if it is too long to read. *)
let run_in ?shown (proc : proc) ~dir command =
  let o =
    Command.run proc
      ("sh" :: "-c" :: {|cd "$0" && exec "$@"|} :: Path.to_string dir :: command)
  in
  match o.code with
  | Some 0 -> o.out
  | Some _ | None ->
      let shown = Option.value shown ~default:command in
      Error.fail (Forge_command_failed (shown, o.err))
