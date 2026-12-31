(** Publishing on a pull request, as the person the forge's command is logged in
    as. What is drafted here becomes one review there. *)

open Model
open Storage
open Types

val require_commentable :
  Context.t -> forge_kind -> patchset -> New_thread.t -> unit
(** Fails unless the forge takes a comment on lines of a patchset. *)

val publish :
  Context.t ->
  Store.Reviews.row ->
  pull_request ->
  Verdict.t ->
  body:string option ->
  Published.outcome
(** Publish the actor's draft and read back what the forge has then. Either all
    that is written in it is published or none; the state changes follow, and
    those that fail stay in the draft. A submit cut off before its outcome was
    known is settled first, so that trying again can't publish twice. *)

val comment :
  Context.t ->
  Store.Reviews.row ->
  pull_request ->
  body:string ->
  review_comment option
(** Comment on the pull request as a whole, at once, leaving the draft. [None]
    if it was published but couldn't be read back yet. *)
