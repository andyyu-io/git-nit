(** The code indexes: where symbols occur in the files of a commit. They are in
    a database of their own, which can be deleted at the cost of indexing again.
*)

open Model
open Types

type symbol =
  | Global of string  (** The same symbol wherever the index has the name. *)
  | Local of string  (** A symbol of the one document it is in. *)

type occurrence = { range : code_range; symbol : symbol; role : Symbol_role.t }

type relationship = {
  symbol : symbol;
  relation : Symbol_relation.t;
  other : symbol;
}

type document = {
  path : string;  (** From the repository's root. *)
  occurrences : occurrence list;  (** Without duplicates. *)
  relationships : relationship list;
      (** Of the symbols it defines, without duplicates. *)
}

type t
(** A connection. *)

val path : common_dir:string -> string
(** Where a repository's code indexes live. *)

val open_ :
  sw:Eio.Switch.t -> stdenv:Caqti_eio.stdenv -> string -> Migrator.last -> t
(** Open a database, bringing its schema to the code's latest version. *)

val close : t -> unit

val replace : t -> Oid.t -> document list -> unit
(** Store a commit's index in place of any it has, in one transaction. A path
    may have several documents, from different indexers. *)

(** {1 Looking up} *)

type tx
(** A transaction in progress. *)

val read : t -> (tx -> 'a) -> 'a
(** Run queries that see one snapshot of the database. *)

type index
(** One commit's index. *)

val find : tx -> Oid.t -> index option

type symbol_id
(** A symbol of one index. *)

type found = { id : symbol_id; at : code_range }

val covering : tx -> index -> path:string -> code_position -> found list
(** The occurrences in a file whose ranges have the character at a position. *)

val ranges : tx -> index -> path:string -> code_range list
(** The ranges of a file's occurrences that have a character, once for each
    symbol and role. *)

val locations : tx -> symbol_id -> Symbol_role.t -> location list
(** Where a symbol occurs in a role. *)

val others : tx -> symbol_id -> Symbol_relation.t -> symbol_id list
(** The symbols this one has the relation to. *)

val related_to : tx -> symbol_id -> Symbol_relation.t -> symbol_id list
(** The symbols that have the relation to this one. *)
