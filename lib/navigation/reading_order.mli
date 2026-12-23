(** The order to read changed files in, by which uses which. *)

open Model.Types

type use = { user : Path.t; used : Path.t }
(** One file uses something that another defines or declares, both by path. *)

val sort : uses:use list -> Path.t list -> Path.t list
(** The files by path, except that what a file uses comes just before it, and
    each directory's files stay together, as do a directory's files with the
    same name up to the first dot, such as [a.ml], [a.mli] and [a.test.ts]. A
    group uses what its files use. Where files use each other, the one reached
    first comes last. *)
