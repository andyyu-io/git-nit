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
  ended_onto : Oid.t option;
      (** Where that branch was when it was merged or closed, if it has been. *)
  head : Oid.t;
}

type comment = {
  id : Comment_id.t;
  author : author;
  body : string;
  created_at : Time.t;
  review : Forge_review_id.t;  (** The {!review} it was published in. *)
}

type thread = {
  id : Forge_thread_id.t;
  commit : Oid.t;  (** The head it was started on. *)
  path : Path.t;
  side : Side.t;
  lines : Line_range.t;
  quoted : string;
  is_resolved : bool;
  can_change : bool;
      (** Whether the person asking may resolve it, or reopen it if it is. *)
  first : comment;
  replies : comment list;  (** Oldest first. *)
}

type whole_comment = {
  id : Comment_id.t;
  author : author;
  body : string;
  created_at : Time.t;
}
(** A comment that is on no lines: on the pull request as a whole, or on a file
    as a whole, which it then names. *)

type verdict = Given of Verdict.t | Dismissed

type review = {
  id : Forge_review_id.t;
  author : author;
  verdict : verdict;
  body : string option;
  commit : Oid.t option;  (** The head it was submitted on, if any. *)
  is_viewers : bool;  (** Whether the person asking submitted it. *)
  submitted_at : Time.t;
}

type contents = {
  details : details;
  state : Review_state.t;
  reviews : review list;
      (** With one of its own for each comment on lines that the forge gives no
          review. Oldest first. *)
  comments : whole_comment list;  (** Oldest first. *)
  threads : thread list;  (** Oldest first. *)
  verdicts : Verdict.t list;  (** Those the person asking may give. *)
}

type new_thread = {
  path : Path.t;  (** Its name at the head, on either side. *)
  side : Side.t;
  lines : Line_range.t;
  body : string;
}

type own_draft = {
  id : Forge_review_id.t;
  url : string;
  note : string option;  (** On the pull request as a whole. *)
  comments : string list;  (** The text of each, on lines or in reply. *)
}

type resolution = Resolve | Reopen

(** The lines of a changed file that a thread can be on. *)
type commentable =
  | Shown of { context : int }
      (** Those a diff with this many lines of context shows. *)
  | Any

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

  val commentable : commentable

  (** Publishing, as the person the forge's command is logged in as. A draft on
      the forge is seen only by them until it's published, all at once. They can
      have one on each pull request. *)

  val own_draft : proc -> dir:Path.t -> int -> own_draft option

  val start_draft :
    proc ->
    dir:Path.t ->
    int ->
    head:Oid.t ->
    new_thread list ->
    Forge_review_id.t
  (** Draft threads on the diff of a head. If the forge refuses it, there is no
      draft. *)

  val draft_reply :
    proc ->
    dir:Path.t ->
    int ->
    draft:Forge_review_id.t ->
    thread:Forge_thread_id.t ->
    string ->
    unit

  val discard_draft : proc -> dir:Path.t -> int -> Forge_review_id.t -> unit
  (** Fails if it has been published. *)

  val publish_draft :
    proc ->
    dir:Path.t ->
    int ->
    Forge_review_id.t ->
    Verdict.t ->
    body:string option ->
    unit
  (** It becomes the {!review} of the same id. *)

  val post_comment : proc -> dir:Path.t -> int -> string -> Comment_id.t
  (** Comment on the pull request as a whole, at once, whatever is in a draft.
  *)

  val resolve :
    proc -> dir:Path.t -> int -> Forge_thread_id.t -> resolution -> unit
end

(* What a forge's own command prints when run in [dir]: it holds the
   credentials, and has no flag for the directory to run in. [shown] is the
   command as a failure names it, if it is too long to read. *)
let run_in ?shown ?stdin (proc : proc) ~dir command =
  let shown = Option.value shown ~default:command in
  let o =
    Command.run ?stdin proc
      ("sh" :: "-c" :: {|cd "$0" && exec "$@"|} :: Path.to_string dir :: command)
  in
  match o.code with
  | Some 0 -> o.out
  (* The shell's code for a command it can't find. *)
  | Some 127 -> Error.fail (Forge_command_missing (List.hd command))
  | Some _ | None -> Error.fail (Forge_command_failed (shown, o.err))
