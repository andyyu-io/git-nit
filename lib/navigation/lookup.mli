(** Finds what a commit's index knows about a symbol. *)

open Model
open Types

val is_indexed : Eio_unix.Stdenv.base -> Git.repo -> Oid.t -> bool
val has_file : Eio_unix.Stdenv.base -> Git.repo -> Oid.t -> path:Path.t -> bool

val errors : Eio_unix.Stdenv.base -> Git.repo -> Oid.t -> index_errors option
(** What its indexers found wrong with a commit's files, if anything. Fails with
    {!Error.Commit_not_indexed} if the commit has no index. *)

val locate :
  Eio_unix.Stdenv.base ->
  Git.repo ->
  Oid.t ->
  Symbol_query.t ->
  path:Path.t ->
  code_position ->
  location list
(** Where the symbol at a position in a file is, by path, then position, each
    once; nothing if no symbol is there. Fails with {!Error.Commit_not_indexed}
    if the commit has no index.

    A definition is where the symbol is defined, or declared if the index has no
    definition. References are uses only, including those of symbols the indexer
    says are referenced together. An implementation is the definition of a
    symbol that implements this one. *)

val hover :
  Eio_unix.Stdenv.base ->
  Git.repo ->
  Oid.t ->
  path:Path.t ->
  code_position ->
  symbol_docs list
(** What the index says each symbol at a position in a file is, leaving out
    those it says nothing about, such as most of a library's. Fails with
    {!Error.Commit_not_indexed} if the commit has no index. *)

val uses :
  Eio_unix.Stdenv.base ->
  Git.repo ->
  Oid.t ->
  Path.t list ->
  Reading_order.use list
(** What these files of a commit use of any others, by path. Fails with
    {!Error.Commit_not_indexed} if the commit has no index. *)

val names :
  Eio_unix.Stdenv.base -> Git.repo -> Oid.t -> path:Path.t -> file_names
(** The names in a file that a query of {!locate} finds something for, by
    position, each once, with every symbol that has an occurrence there. Fails
    with {!Error.Commit_not_indexed} if the commit has no index. *)
