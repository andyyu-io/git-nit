(** The local branches, each compared with its base: the base of its live
    review, or else {!Repository.default_base}. *)

open Model
open Types

val list : Session.t -> branch list
(** Every one, the most recently committed first. *)

val show : Session.t -> string -> branch_detail
(** One by name, with its commits that aren't on its base. *)
