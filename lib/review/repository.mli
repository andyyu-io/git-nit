(** The git repository: its commits, files and branches. *)

open Model
open Types

val describe : Session.t -> repository
(** The repository the operations act on, as the web API names it. *)

val require_commit : Session.t -> Oid.t -> unit
(** Fail with {!Error.Commit_not_found} unless the repository has the commit. *)

val head : Session.t -> Oid.t
(** The commit checked out. *)

val commits : Session.t -> from:Oid.t -> to_:Oid.t -> commit list
(** The commits after [from] up to [to_], oldest first. *)

val diff : Session.t -> from:Oid.t -> to_:Oid.t -> diff
(** What changed from one commit to another. *)

val blob : Session.t -> Blob_id.t -> string
(** A file's contents. *)

val commit : Session.t -> Oid.t -> commit
(** One commit. *)

val file : Session.t -> Oid.t -> Path.t -> file_version
(** A file at a commit, by its path from the repository's root. *)

val default_base : Session.t -> string
(** The branch a review merges into unless it names another: the default branch
    of [origin], or [main] if git doesn't know one. *)

val branch_at : Session.t -> Oid.t -> string option
(** The first local branch, by name, that points at a commit. *)
