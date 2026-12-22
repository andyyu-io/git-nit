(** The code indexes: where symbols occur in the files of a commit. They are in
    a database of their own, which can be deleted at the cost of indexing again.
*)

open Model
open Types

type position = {
  line : int;  (** From 0. *)
  character : int;  (** In UTF-16 code units from the line's start, from 0. *)
}

type range = { start : position; end_ : position  (** Just after it. *) }

type symbol =
  | Global of string  (** The same symbol wherever the index has the name. *)
  | Local of string  (** A symbol of the one document it is in. *)

type occurrence = { range : range; symbol : symbol; role : Symbol_role.t }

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
