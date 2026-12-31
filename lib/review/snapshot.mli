(** Everything published on a review, read at one moment, and what callers see
    of it. For the operations alone. *)

open Model
open Storage
open Types

type t = {
  review : Store.Reviews.row;
  patchsets : patchset list;
  threads : Published.thread list;
  comments : Store.Comments.row list;
  states : Store.State_changes.row list;
  batches : Published.batch list;
  review_comments : review_comment list;
  verdicts : Verdict.t Published.allowed;
}

val read_in : Store.tx -> Review_id.t -> t
(** Fails with {!Error.Review_not_found}. *)

val read : Context.t -> Review_id.t -> t
(** As {!read_in}, in a transaction of its own. *)

val side_oid : Side.t -> patchset -> Oid.t

val anchors :
  Context.t ->
  Store.Reviews.row ->
  patchset list ->
  made_on:Published.made_on ->
  side:Side.t ->
  path:Path.t ->
  Line_range.t ->
  anchor
(** Follows lines from the version a thread was started or drafted on to the
    latest patchset of a review, through a rename of their file. If that
    version's commit is gone the thread is outdated: there is nothing to follow.
*)

val thread_states : t -> thread_state list
(** The state of each thread, without the git diffs {!thread_views} follows
    their lines through. *)

val verdicts : Context.t -> t -> verdict list
(** Those the actor may submit a batch with; none if they may not submit. *)

val thread_views : Context.t -> t -> thread list
val batch_views : Context.t -> t -> batch list
val review_view : Context.t -> Review_id.t -> review
