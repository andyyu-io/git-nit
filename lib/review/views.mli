(** What callers see, assembled from stored rows. Pure. *)

open Model
open Storage
open Types

val thread :
  review:Review_id.t ->
  patchsets:patchset list ->
  anchor:anchor ->
  valid_transitions:(thread_state -> thread_state list) ->
  Store.Comments.row list ->
  Published.thread ->
  thread
(** A thread with its own comments; [valid_transitions] gives the states the
    viewer may move it to from the state it is in. *)

val latest_change :
  Store.State_changes.row list -> Store.State_changes.row option
(** Of a thread's own state changes, oldest first. *)

val draft_entry :
  anchor:
    (made_on:Published.made_on ->
    side:Side.t ->
    path:Path.t ->
    Line_range.t ->
    anchor) ->
  Store.Drafts.row ->
  draft_entry
(** An entry of a draft; [anchor] gives where lines of a patchset are now. *)

val batch :
  viewer:Author.t ->
  patchsets:patchset list ->
  threads:thread_change list ->
  comment:review_comment option ->
  Published.batch ->
  batch

val thread_changes :
  Store.Comments.row list ->
  Store.State_changes.row list ->
  Batch_no.t ->
  thread_change list
(** What a batch did to each thread it has comments or state changes on, by
    number. Takes the review's comments and state changes, oldest first. *)

val summary :
  Store.Reviews.row -> patchset list -> thread_state list -> review_summary
(** Takes the state of each of the review's threads. *)

val review : Store.Reviews.row -> patchset list -> thread_state list -> review
(** As {!summary}. *)

val detail :
  verdicts:verdict list ->
  valid_transitions:review_state_kind list ->
  Store.Reviews.row ->
  patchset list ->
  thread list ->
  batch list ->
  review_comment list ->
  review_detail

val viewed_file : Store.Viewed_files.row -> viewed_file

val event :
  Store.Reviews.row ->
  patchset list ->
  thread list ->
  batch list ->
  review_comment list ->
  Store.Events.row ->
  event
(** An event on a review, from all the review's patchsets, threads, batches and
    comments. *)

val watch_events : event -> watch_event list
(** What [watch] prints for an event: for a batch, each thing it did, thread by
    thread, then its comment on the review and verdict. Nothing for a batch that
    did nothing, because each of its state changes conflicted. *)
