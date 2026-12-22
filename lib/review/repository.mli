(** The git repository: its commits, files and branches. *)

open Model
open Types

val describe : Session.t -> repository
(** The repository the operations act on, as the web API names it. *)

val require_commit : Session.t -> Oid.t -> unit
(** Fail with {!Error.Commit_not_found} unless the repository has the commit. *)

val commits : Session.t -> from:Oid.t -> to_:Oid.t -> commit list
(** The commits after [from] up to [to_], oldest first. *)

val diff : Session.t -> from:Oid.t -> to_:Oid.t -> diff
(** What changed from one commit to another. *)

val blob : Session.t -> Blob_id.t -> string
(** A file's contents. *)

val commit : Session.t -> Oid.t -> commit
(** One commit. *)

val file : Session.t -> Oid.t -> string -> file_version
(** A file at a commit, by its path from the repository's root. *)

(** {1 Branches}

    Each branch is compared with its base: the base of its live review, or else
    {!default_base}. *)

val default_base : string
(** The branch a review merges into unless it names another. *)

val branches : Session.t -> branch list
(** The local branches, the most recently committed first. *)

val branch : Session.t -> string -> branch_detail
(** A local branch, by name, with its commits that aren't on its base. *)

val branch_at : Session.t -> Oid.t -> string option
(** The first local branch, by name, that points at a commit. *)
