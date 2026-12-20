(** The git operations git-nit needs, run through the [git] command. *)

open Types
module String_set : Set.S with type elt = string

type proc = Eio_unix.Process.mgr_ty Eio.Resource.t

type repo
(** A working tree and the git directory shared by all its worktrees. *)

val discover : proc -> string -> repo
val root : repo -> string
val common_dir : repo -> string

val user_name : repo -> string option
(** [user.name] from git config, if it is set. *)

val current_branch : repo -> string
(** The branch checked out in the repo's working tree. *)

val resolve_branch : repo -> string -> Oid.t option
(** The commit a local branch points at, if the branch exists. *)

val merge_base : repo -> base:string -> Oid.t -> Oid.t
(** Where a commit forked from the local branch [base]. *)

val file_lines : repo -> Oid.t -> string -> string list option
(** The lines of a file at a commit, or [None] if it has no such file. *)

val changed_paths : repo -> Oid.t -> Oid.t -> String_set.t
(** Paths that differ between two commits. *)
