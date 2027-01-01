(** Reviews, their threads, and the files each person has viewed in them. *)

open Model
open Types

val request :
  Session.t ->
  ?head:string ->
  ?base:string ->
  title:string ->
  body:string ->
  unit ->
  review
(** Open a review of [head], by default the branch checked out in the
    repository's working tree, onto [base], by default
    {!Repository.default_base}. *)

val list :
  Session.t ->
  ?state:Review_state_kind.t ->
  ?decision:Review_decision.t ->
  ?order:Review_order.t ->
  ?after:Review_cursor.t ->
  ?limit:int ->
  unit ->
  review_page
(** Up to [limit] reviews, or all of them, after a cursor from an earlier page.
    The newest come first unless [order] says otherwise. [limit] must be at
    least 1. Raises [Invalid_argument] if [after] is from a list with another
    sort. *)

val counts : Session.t -> review_counts
val show : Session.t -> Review_id.t -> review_detail
val threads : Session.t -> Review_id.t -> Thread_state.t option -> thread list

val thread : Session.t -> Review_id.t -> Thread_no.t -> thread
(** One thread, as the actor sees it. *)

val edit :
  Session.t ->
  ?title:string ->
  ?body:string ->
  ?base:string ->
  Review_id.t ->
  review
(** Replace the title, the description or the base branch; the old text isn't
    kept. A new base branch records a new snapshot, compared with it, if it
    isn't the latest snapshot's. By the author, while the review is open. *)

val comment : Session.t -> Review_id.t -> body:string -> review_comment
(** Comment on the review as a whole, at once. It is no part of a batch: it
    isn't a review, and the actor's draft stays as it is. By anyone, while the
    review is open. *)

val close : Session.t -> Review_id.t -> Review_outcome.t -> review
(** By the author or a reviewer, while the review is open. Nothing checks that
    the branch was merged. It keeps what reviewers decided. *)

val sync : Session.t -> unit
(** Record a new snapshot of each review whose branch has moved. *)

(** {1 Viewed files}

    Each person marks files of a review's diff as viewed. A mark keeps the
    file's path and the old and new blobs of the diff they saw, as the caller
    gives them; whoever shows a diff counts a file as viewed while it has those
    blobs. Nothing checks them against the review's diff. *)

val viewed : Session.t -> Review_id.t -> viewed_files
(** The files the actor has marked viewed in the review. *)

val mark_viewed : Session.t -> Review_id.t -> viewed_file -> viewed_files
(** Mark a file viewed with the blobs it was seen with, replacing any earlier
    mark of its path; the files viewed now. *)

val unmark_viewed : Session.t -> Review_id.t -> Path.t -> viewed_files
(** Take back the actor's mark on a path, if they made one; the files viewed
    now. *)
