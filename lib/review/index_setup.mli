(** Suggests an index command for a repository, from the languages of the
    projects in it. *)

open Model
open Types

val all_markers : string list
(** The names of the files that say a directory is a project, such as [go.mod]
    or [*.sln]. *)

val command : repository:string -> Path.t list -> Index_command.t option
(** A command that indexes every project among these paths, which are from the
    repository's root, or [None] if there are none. [repository] names a project
    at the root. *)

val git_config : Index_command.t -> string
(** The shell command that sets it in the repository's own git config. *)
