(** What is published on a review of a local branch: kept in the database, and
    nowhere else. *)

open Model
open Storage
open Types
include Published.S

val publish :
  Context.t ->
  Store.Reviews.row ->
  Verdict.t ->
  body:string option ->
  patchset:Patchset_no.t ->
  Published.outcome
(** Publish the actor's draft as one batch on the patchset, and empty it. The
    caller has checked that the actor may give the verdict. *)

val comment : Context.t -> Store.Reviews.row -> body:string -> review_comment
(** Comment on the review as a whole, at once, leaving the draft. *)
