(** A thin layer over SQLite: a connection, statements and transactions. *)

type t
type value = Sqlite3.Data.t
type row

(** A statement. Every one is made at startup with {!Sql.v} and recorded, so a
    test can check the query plan of each. A connection prepares each statement
    the first time it runs and reuses it until the connection closes. *)
module Sql : sig
  type t

  val v : string -> t
  val text : t -> string

  val all : unit -> t list
  (** Every statement made so far, in the order they were made. *)
end

val open_ : string -> t
(** Open a database in WAL mode with a busy timeout, so several processes can
    use it at once. *)

val close : t -> unit
(** Finalize the connection's prepared statements and close it. *)

val exec : t -> Sql.t -> value list -> unit
val query : t -> Sql.t -> value list -> (row -> 'a) -> 'a list
val query_one : t -> Sql.t -> value list -> (row -> 'a) -> 'a

val exec_script : t -> string -> unit
(** Run several statements, such as a migration. *)

val query_plan : t -> Sql.t -> string list
(** What [EXPLAIN QUERY PLAN] says about a statement, one step per line. *)

val data_version : t -> int
(** Changes whenever another connection commits a write. *)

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
  val null : value
end

module Col : sig
  val text : row -> int -> string
  val int : row -> int -> int
  val text_opt : row -> int -> string option
  val int_opt : row -> int -> int option
end
