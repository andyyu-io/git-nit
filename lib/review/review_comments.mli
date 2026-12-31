(** Comments on a review as a whole, published by themselves. *)

open Model
open Types

val publish : Session.t -> Review_id.t -> body:string -> commented
(** Comment at once, on its forge if it is of a pull request. It is no part of a
    batch: it isn't a review, and the actor's draft stays as it is. By anyone,
    while the review is open or approved, but on a pull request only by a
    person. *)
