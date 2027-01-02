(** A thin layer over Caqti's SQLite driver: a connection, typed statements and
    transactions. Caqti prepares each statement once per connection and reuses
    it. *)

(** A statement. Every one is made at startup with {!Sql.v} and recorded, so a
    test can check the query plan of each. *)
module Sql : sig
  type ('a, 'b, 'm) t constraint 'm = [< `Zero | `One | `Many ]

  val v : ('a, 'b, 'm) Caqti.Template.Request_type.t -> string -> ('a, 'b, 'm) t
  (** A statement with its parameter type, row type and how many rows it
      returns, e.g. [T.(int -->* string)]. *)

  type 'a inserts
  (** Statements that insert rows many at a time: each statement goes to a
      system thread and back, which takes longer than inserting a row. *)

  val inserts : 'a Caqti.Template.Row_type.t -> (string -> string) -> 'a inserts
  (** The type of one row, and the statement's text given its rows, which go
      after [VALUES]. *)

  type any
  (** A recorded statement, whatever its types. *)

  val text : any -> string

  val all : unit -> any list
  (** Every statement made so far, in the order they were made. *)
end

type t
(** An open database. One fiber uses it at a time: the others wait for its
    transaction to end. *)

type tx
(** A transaction in progress. *)

val open_ : sw:Eio.Switch.t -> stdenv:Caqti_eio.stdenv -> Path.t -> t
(** Open a database in WAL mode with a busy timeout, so several processes can
    use it at once. *)

val close : t -> unit
(** Finalize the connection's prepared statements and close it. *)

val read : t -> (tx -> 'a) -> 'a
(** Run queries that see one snapshot of the database. *)

val write : t -> (tx -> 'a) -> 'a
(** Run queries in a transaction that takes the write lock at once; roll back if
    the callback raises. *)

val shrink : t -> unit
(** Give the space of deleted rows back to the filesystem. The first time
    rewrites the whole file, so that later ones needn't. *)

val exec : tx -> ('a, unit, [< `Zero ]) Sql.t -> 'a -> unit

val insert_all : tx -> 'a Sql.inserts -> 'a list -> unit
(** Insert rows in order. *)

val affected : tx -> ('a, unit, [< `Zero ]) Sql.t -> 'a -> int
(** Run a statement and say how many rows it changed. *)

val find : tx -> ('a, 'b, [< `One ]) Sql.t -> 'a -> 'b
val find_opt : tx -> ('a, 'b, [< `Zero | `One ]) Sql.t -> 'a -> 'b option
val collect : tx -> ('a, 'b, [< `Zero | `One | `Many ]) Sql.t -> 'a -> 'b list

val exec_script : tx -> string -> unit
(** Run several statements, such as a migration. *)

val query_plan : tx -> Sql.any -> string list
(** What [EXPLAIN QUERY PLAN] says about a statement, one step per line. *)

val data_version : tx -> int
(** Changes whenever another connection commits a write. *)

val sqlite_version : tx -> string
(** The version of the SQLite library, such as [3.54.1]. *)

val user_version : tx -> int
(** A number of our own kept in the file: 0 until it is set. *)

val set_user_version : tx -> int -> unit
(** A signed 32-bit number. *)
