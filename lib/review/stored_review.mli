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

val sync : Context.t -> Store.Reviews.row -> bool
(** Record a new patchset if the review's branch has moved; whether it did. *)

val synced : Context.t -> Review_id.t -> Store.Reviews.row
(** The review, after recording a patchset if its branch has moved. *)

val refresh : Context.t -> Review_id.t -> unit
(** Fails as {!require} does, and records a new patchset if the review's branch
    has moved. *)

val latest_patchset : Context.t -> Review_id.t -> patchset
