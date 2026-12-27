(** The attributes of one file at a time, read from a [git check-attr] that
    stays running for the commit last asked about. *)

open Model
open Types

type t

val make : sw:Eio.Switch.t -> Coprocess.proc -> git_dir:Path.t -> t

val read : t -> Oid.t -> Path.t -> Attributes.t
(** What [.gitattributes] says of a file, as committed. The attributes files
    that aren't committed are as they were when the process started. *)
