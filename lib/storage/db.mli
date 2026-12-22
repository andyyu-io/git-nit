(** A thin layer over Caqti's SQLite driver: a connection, typed statements and
    transactions. Caqti prepares each statement once per connection and reuses
    it. A connection must be used by one fiber at a time. *)

(** A statement. Every one is made at startup with {!Sql.v} and recorded, so a
    test can check the query plan of each. *)
module Sql : sig
  type ('a, 'b, 'm) t constraint 'm = [< `Zero | `One | `Many ]

  val v : ('a, 'b, 'm) Caqti.Template.Request_type.t -> string -> ('a, 'b, 'm) t
  (** A statement with its parameter type, row type and how many rows it
      returns, e.g. [T.(int -->* string)]. *)

  type any
  (** A recorded statement, whatever its types. *)

  val text : any -> string

  val all : unit -> any list
  (** Every statement made so far, in the order they were made. *)
end

type t

val open_ : sw:Eio.Switch.t -> stdenv:Caqti_eio.stdenv -> string -> t
(** Open a database in WAL mode with a busy timeout, so several processes can
    use it at once. *)

val close : t -> unit
(** Finalize the connection's prepared statements and close it. *)

val exec : t -> ('a, unit, [< `Zero ]) Sql.t -> 'a -> unit

val affected : t -> ('a, unit, [< `Zero ]) Sql.t -> 'a -> int
(** Run a statement and say how many rows it changed. *)

val find : t -> ('a, 'b, [< `One ]) Sql.t -> 'a -> 'b
val find_opt : t -> ('a, 'b, [< `Zero | `One ]) Sql.t -> 'a -> 'b option
val collect : t -> ('a, 'b, [< `Zero | `One | `Many ]) Sql.t -> 'a -> 'b list

val exec_script : t -> string -> unit
(** Run several statements, such as a migration. *)

val query_plan : t -> Sql.any -> string list
(** What [EXPLAIN QUERY PLAN] says about a statement, one step per line. *)

val data_version : t -> int
(** Changes whenever another connection commits a write. *)

val deferred : t -> (unit -> 'a) -> 'a
(** Run in a read transaction, so every query sees the same snapshot. *)

val immediate : t -> (unit -> 'a) -> 'a
(** Run in a transaction that takes the write lock at once; roll back if it
    raises. *)
