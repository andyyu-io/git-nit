(** A thin layer over SQLite: a connection, statements and transactions. *)

type t
type value = Sqlite3.Data.t
type row

val open_ : string -> t
(** Open a database in WAL mode with a busy timeout, so several processes can
    use it at once. *)

val close : t -> unit
val exec : t -> string -> value list -> unit
val query : t -> string -> value list -> (row -> 'a) -> 'a list
val query_one : t -> string -> value list -> (row -> 'a) -> 'a

val deferred : t -> (unit -> 'a) -> 'a
(** Run in a read transaction, so every query sees the same snapshot. *)

val immediate : t -> (unit -> 'a) -> 'a
(** Run in a transaction that takes the write lock at once; roll back if it
    raises. *)

val last_insert_rowid : t -> int
val changes : t -> int

module Param : sig
  val text : string -> value
  val int : int -> value
  val opt : ('a -> value) -> 'a option -> value
end

module Col : sig
  val text : row -> int -> string
  val int : row -> int -> int
  val text_opt : row -> int -> string option
  val int_opt : row -> int -> int option
end
