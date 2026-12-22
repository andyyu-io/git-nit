(** A database file with a schema, whose connection one fiber uses at a time. *)

type t

val open_ :
  sw:Eio.Switch.t ->
  stdenv:Caqti_eio.stdenv ->
  string ->
  Migrator.last ->
  Migrator.migration list ->
  t
(** Open a file, bringing its schema to the last of the migrations. *)

val close : t -> unit

val read : t -> (Db.t -> 'a) -> 'a
(** Run queries that see one snapshot of the database. *)

val write : t -> (Db.t -> 'a) -> 'a
(** Run queries in a transaction that takes the write lock at once; roll back if
    the callback raises. *)
