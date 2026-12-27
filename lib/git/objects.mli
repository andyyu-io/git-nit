(** Git's objects, read from one [git cat-file] that stays running. *)

open Model
open Types

type t

val make : sw:Eio.Switch.t -> Coprocess.proc -> git_dir:Path.t -> t
val commit_exists : t -> Oid.t -> bool
val blob : t -> Blob_id.t -> string option

type entry = { mode : string; id : string }

val entry : t -> Oid.t -> Path.t -> entry option
(** What a commit has at a path, with its mode as [git ls-tree] prints it. *)
