(** Indexes an OCaml project from the [.cmt] and [.cmti] files dune leaves when
    it builds, rather than by asking [ocamllsp]. *)

open Indexer

type failure =
  | Not_built of Path.t  (** This directory has no [.cmt] files. *)
  | Unreadable of Path.t
      (** This [.cmt] is from another version of OCaml than ours. *)

exception Failed of failure

val message : failure -> string

val index : fs:Fs.t -> Git.repo -> root:Path.t -> Code_index.t
(** Of the dune project whose [_build] is in [root], a directory in the
    repository. Has the [.ml] and [.mli] files git tracks there. A file changed
    since it was built is among the errors. *)
