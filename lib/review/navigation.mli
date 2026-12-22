(** Finds what a commit's index knows about the symbol at a position. *)

open Model
open Storage
open Types

val locate :
  Index_store.tx ->
  Index_store.index ->
  Symbol_query.t ->
  path:string ->
  code_position ->
  location list
(** By path, then position, each once. None if no symbol is there. *)

val names :
  Index_store.tx -> Index_store.index -> path:string -> code_range list
(** The names in a file that a query of {!locate} finds something for, by
    position, each once. *)
