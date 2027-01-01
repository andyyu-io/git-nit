(** The code indexes: where symbols occur in the files of a commit. They are in
    a database of their own, which can be deleted at the cost of indexing again.
*)

open Model
open Types

type t
(** A connection. *)

val path : common_dir:Path.t -> Path.t
(** Where a repository's code indexes live. *)

val open_ : sw:Eio.Switch.t -> stdenv:Caqti_eio.stdenv -> Path.t -> t
(** Open a database. One with another version's schema is emptied. *)

val close : t -> unit

val with_open : Eio_unix.Stdenv.base -> Git.repo -> (t -> 'a) -> 'a
(** Open a repository's code indexes for the callback. *)

val replace : t -> Oid.t -> Scip.document list -> unit
(** Store a commit's index in place of any it has, in one transaction. A path
    may have several documents, from different indexers. *)

val commits : t -> Oid.t list
(** Those with an index. *)

val delete : t -> Oid.t list -> unit
(** Delete the indexes of some commits, and make the file smaller. Each has a
    transaction of its own, so that other writers needn't wait for them all. *)

(** {1 Looking up} *)

type tx
(** A transaction in progress. *)

val read : t -> (tx -> 'a) -> 'a
(** Run queries that see one snapshot of the database. *)

type index
(** One commit's index. *)

val find : tx -> Oid.t -> index option
val created_at : index -> Time.t
val has_file : tx -> index -> path:Path.t -> bool

val errors : tx -> index -> index_errors option
(** What its indexers found wrong with its files, if anything. *)

type found = { id : Symbol_id.t; at : code_range }
(** An occurrence, and the symbol it is of. *)

val covering : tx -> index -> path:Path.t -> code_position -> found list
(** The occurrences in a file whose ranges have the character at a position. *)

val all : tx -> index -> path:Path.t -> found list
(** A file's occurrences that have a character, once for each role. *)

val locations : tx -> Symbol_id.t -> Symbol_role.t -> location list
(** Where a symbol occurs in a role. *)

val docs : tx -> Symbol_id.t -> symbol_docs option
(** What its indexer says a symbol is, if anything. *)

val used_by : tx -> index -> path:Path.t -> Path.t list
(** The other files that define or declare what a file refers to, by path, each
    once. *)

val others : tx -> Symbol_id.t -> Symbol_relation.t -> Symbol_id.t list
(** The symbols this one has the relation to. *)

val related_to : tx -> Symbol_id.t -> Symbol_relation.t -> Symbol_id.t list
(** The symbols that have the relation to this one. *)
