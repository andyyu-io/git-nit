(** A review as it is stored, brought up to date with its branch. For the
    operations alone. *)

open Model
open Storage
open Types

val find : Context.t -> Review_id.t -> Store.Reviews.row
(** Fails with {!Error.Review_not_found}. *)

val require : Context.t -> Review_id.t -> unit
(** Fails as {!find} does if there is no such review. It doesn't look at the
    review's branch: {!refresh} does. *)

val record_if_moved : Context.t -> Store.Reviews.row -> bool
(** Record a new patchset if the review's branch has moved; whether it did. *)

val refresh : Context.t -> Review_id.t -> Store.Reviews.row
(** The review, after recording a new patchset if its branch has moved. Fails as
    {!find} does. *)

val publish :
  Store.tx ->
  Review_id.t ->
  Store.Events.kind ->
  author:Author.t ->
  at:Time.t ->
  unit
(** Log an event on the review, which updates it. *)

val latest_patchset : Context.t -> Review_id.t -> patchset
