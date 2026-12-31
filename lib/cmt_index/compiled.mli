(** What one [.cmt] or [.cmti] file says of the names in its source. *)

open Indexer
module Uid = Ocaml_typing.Shape.Uid
module Shape_reduce = Ocaml_typing.Shape_reduce

type span = { site : Code_index.site; length : int  (** In bytes. *) }
(** Within one line. The path is as the compiler was given it. *)

type name = {
  uid : Uid.t;
  text : string;
  at : span;
  signature : string option;  (** Its type or declaration, in OCaml. *)
  comment : string option;  (** Its documentation comment, as written. *)
}
(** Something defined or declared. *)

type use = { text : string; at : span; target : Shape_reduce.result }
type link = { definition : Uid.t; declaration : Uid.t }

type t = {
  name : string;  (** The compilation unit's. *)
  source : Path.t option;  (** As the compiler was given it. *)
  names : name list;
  uses : use list;
  links : link list;
  shape : Ocaml_typing.Shape.t option;
  env : Ocaml_typing.Env.t;
}

val read : Path.t -> t option
(** Blocks. [None] if the file isn't one that this version of OCaml writes. *)
