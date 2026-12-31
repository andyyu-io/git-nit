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

val fork :
  Context.t -> base:string -> pull_request:pull_request option -> Oid.t -> Oid.t
(** Where a commit of a review forked from its base. *)

val record_if_moved : Context.t -> Store.Reviews.row -> bool
(** Record a new patchset if the review's branch has moved; whether it did. If
    the review's base branch is gone, its base becomes
    {!Repository.default_base}. If there is nothing to compare the branch with,
    as when that is gone too, it logs a warning and records nothing. *)

val record_if_retargeted : Context.t -> Review_id.t -> unit
(** As {!record_if_moved}, but also if where its head forked from its base is
    not where it was. *)

val refresh : Context.t -> Review_id.t -> Store.Reviews.row
(** The review, after recording a new patchset if its branch has moved. Fails as
    {!find} does. *)

val latest_patchset : Context.t -> Review_id.t -> patchset
