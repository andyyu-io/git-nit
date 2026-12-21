(** The rules of a review, as pure checks that raise {!Error.Error}. *)

open Types

type role = As_author | As_reviewer

val role_of : review:Store.Reviews.row -> Author.t -> role

val require_role :
  role -> Error.action -> review:Store.Reviews.row -> Author.t -> unit

val require_live : Store.Reviews.row -> unit

type transition =
  | Allowed
  | Already_there  (** The thread is in that state already. *)
  | Not_allowed

val transition : from:Thread_state.t -> to_:Thread_state.t -> transition

val require_transition :
  Thread_no.t -> from:Thread_state.t -> to_:Thread_state.t -> unit
(** Open becomes addressed; open or addressed becomes resolved; addressed or
    resolved becomes open again. A transition to the state a thread is already
    in passes: it changes nothing, as at submit. *)

val transition_action : Thread_state.t -> Error.action
(** The action that moves a thread into a state. *)

val transition_role : Thread_state.t -> role
(** Who may move a thread into a state. *)

val valid_thread_transitions :
  review:Store.Reviews.row ->
  Author.t ->
  from:Thread_state.t ->
  Thread_state.t list
(** The states someone may move a thread in [from] to: by its transitions and
    their role, and none once the review is closed. *)

val valid_review_transitions : Store.Reviews.row -> Review_state.t list
(** The states anyone may set the review to: closed while it is open or
    approved, for its author and reviewers alike, as on GitHub. *)

val verdicts : review:Store.Reviews.row -> Author.t -> Verdict.t list
(** The verdicts someone may submit a batch with: reviewer-only ones for
    reviewers, and none once the review is closed. *)

val verdict_action : Verdict.t -> Error.action option
(** The reviewer-only action a verdict takes, if any. *)

val verdict_state : Verdict.t -> Review_state.t option
(** The state a verdict puts the review in, if it changes it. *)

val require_submittable :
  Review_id.t -> entries:int -> body:string option -> Verdict.t -> unit
(** A batch must publish draft entries, carry a body, or give a verdict. *)

val quote : Line_range.t -> path:string -> string list -> string
(** The lines of a file a new thread quotes, checking the range. *)

val file_path : file_diff -> string
(** What names a file of a diff: its new path, or its old one if it was deleted.
*)

val mark : file_diff -> viewed_at:Time.t -> Store.Viewed_files.row
(** A file of a diff marked viewed, with its blobs as the diff has them. *)

val viewed : Store.Viewed_files.row list -> file_diff list -> string list
(** The paths of the files of a diff that are still viewed, in the diff's order:
    those marked viewed with the old and new blobs they have in it now. *)
