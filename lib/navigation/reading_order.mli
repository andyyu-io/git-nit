(** The order to read changed files in, by which uses which. *)

type use = { user : string; used : string }
(** One file uses something that another defines or declares, both by path. *)

val sort : uses:use list -> string list -> string list
(** The files by path, except that what a file uses comes just before it, and
    each directory's files stay together. A directory uses what its files use.
    Where files use each other, the one reached first comes last. *)
