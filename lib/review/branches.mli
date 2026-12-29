(** The local branches, each compared with its base: the base of its live
    review, or else {!Repository.default_base}. *)

open Model
open Types

val list :
  Session.t ->
  ?direction:Direction.t ->
  ?after:Branch_cursor.t ->
  ?limit:int ->
  unit ->
  branch_page
(** Up to [limit] branches, or all of them, after a cursor from an earlier page.
    They are ordered by when their heads were written, the newest first unless
    [direction] says otherwise. [limit] must be at least 1. *)

val show : Session.t -> string -> branch_detail
(** One by name, with its commits that aren't on its base. *)
