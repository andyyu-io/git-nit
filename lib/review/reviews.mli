(** Reviews, their threads, and the files each person has viewed in them. *)

open Model
open Types

val request :
  Session.t ->
  ?head:string ->
  title:string ->
  body:string ->
  base:string ->
  ?pull_request:pull_request ->
  unit ->
  review
(** Open a review of [head], by default the branch checked out in the
    repository's working tree. [pull_request] is the one the branch was fetched
    from, if any. *)

val list : Session.t -> Review_state_kind.t option -> review_summary list
val show : Session.t -> Review_id.t -> review_detail
val threads : Session.t -> Review_id.t -> Thread_state.t option -> thread list

val thread : Session.t -> Review_id.t -> Thread_no.t -> thread
(** One thread, as the actor sees it. *)

val edit : Session.t -> Review_id.t -> body:string -> review
(** Replace the description; the old text isn't kept. By the author, while the
    review is open or approved. *)

val close : Session.t -> Review_id.t -> review
(** By the author or a reviewer, while the review is open or approved. *)

val sync : Session.t -> unit
(** Record a new patchset of each review whose branch has moved. *)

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
