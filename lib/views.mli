(** What callers see, assembled from stored rows. Pure. *)

open Types

val thread :
  viewer:Author.t ->
  review:Review_id.t ->
  outdated:bool ->
  Store.Comments.row list ->
  Store.State_changes.row list ->
  Store.Threads.row ->
  thread
(** A thread as the viewer sees it, from its own comments and state changes: its
    published state, and the viewer's pending one. *)

val batch : touched:Thread_no.t list -> Store.Batches.row -> batch

val touched :
  Store.Comments.row list ->
  Store.State_changes.row list ->
  Batch_no.t ->
  Thread_no.t list
(** Threads a batch has comments or state changes on. *)

val summary :
  Store.Reviews.row -> revision list -> thread list -> review_summary

val review : Store.Reviews.row -> revision list -> thread list -> review

val detail :
  Store.Reviews.row ->
  revision list ->
  thread list ->
  batch list ->
  review_detail
