(** The code indexes: where symbols occur in the files of a commit. They are in
    a database of their own, which can be deleted at the cost of indexing again.
*)

open Model
open Types

type t
(** A connection. *)

val path : common_dir:string -> string
(** Where a repository's code indexes live. *)

val open_ : sw:Eio.Switch.t -> stdenv:Caqti_eio.stdenv -> string -> t
(** Open a database. One with another version's schema is emptied. *)

val close : t -> unit

val replace : t -> Oid.t -> Scip.document list -> unit
(** Store a commit's index in place of any it has, in one transaction. A path
    may have several documents, from different indexers. *)
