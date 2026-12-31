(** Each person builds a draft of entries on a review: new threads, replies and
    state changes. Only they see it. {!submit} applies the entries in order and
    publishes them as one batch; until then threads and comments show only what
    has been published. Every entry is checked when it is drafted. *)

open Model
open Types

val show : Session.t -> Review_id.t -> draft
(** The actor's draft, each new thread with where its lines are now. *)

val comment : Session.t -> Review_id.t -> New_thread.t -> draft_entry
(** Draft a thread on lines of the latest patchset. It gets its number when
    submitted. *)

val reply :
  Session.t ->
  Review_id.t ->
  Thread_no.t ->
  body:string ->
  suggestion:string option ->
  draft_entry
(** Draft a comment on a published thread. *)

val set_state :
  Session.t ->
  Review_id.t ->
  Thread_no.t ->
  Thread_state.t ->
  body:string option ->
  draft_entry
(** Draft moving a thread to a state, with an optional comment. Only the author
    marks a thread addressed, as of the latest patchset; only a reviewer
    resolves or reopens one. *)

val edit :
  Session.t -> Review_id.t -> Draft_entry_id.t -> body:string -> draft_entry
(** Replace the text of one entry in the actor's draft; the old text isn't kept.
    What is submitted can't be edited. *)

val discard : Session.t -> Review_id.t -> Draft_entry_id.t -> draft
(** Remove one entry from the actor's draft; the draft left. *)

val submit :
  Session.t -> Review_id.t -> Verdict.t -> body:string option -> submitted
(** Apply the actor's draft and publish it as one batch. Never fails because
    someone else acted first: a state change the thread can no longer make is
    reported as a conflict, with who made the change it conflicts with, and its
    comment is still posted. A change to the state the thread is already in
    counts as applied. Approving or requesting changes is for reviewers only.

    On a review of a pull request it is published on the forge, by
    {!Forge_publishing}: that can fail, and then nothing was published. A state
    change the forge refuses is one of the failures, and stays in the draft. *)
