(** The git operations git-nit needs, run through the [git] command. *)

open Model
open Types

type proc = Eio_unix.Process.mgr_ty Eio.Resource.t

type repo
(** A working tree and the git directory shared by all its worktrees. *)

val discover : sw:Eio.Switch.t -> proc -> Path.t -> repo
(** The repository a directory is in. The git process that reads its objects,
    once any are read, stays running until the switch ends. *)

val root : repo -> Path.t
val common_dir : repo -> Path.t

type config_source =
  | Config  (** Git config, as git reads it for the repository. *)
  | File of Path.t
      (** This file alone, by path from the working tree's root. *)
  | Blob of Blob_id.t  (** A file's contents alone. *)

val config_value : ?source:config_source -> repo -> string -> string option
(** A variable's value, if it is set in [source], by default [Config]. *)

val set_local_config : repo -> string -> string -> unit
(** Set a variable in the repository's own config file, which its worktrees
    share. *)

val user_name : repo -> string option
(** [user.name] from git config, if it is set. *)

type config_entry = {
  name : string;  (** The variable's name within its section. *)
  value : string option;  (** [None] for a variable set with no [=]. *)
}

val config_section : repo -> string -> config_entry list
(** The variables set in a section of git config, such as [nit.keys], from every
    file git reads for the repository, in the order it reads them: a later one
    overrides an earlier. *)

val current_branch : repo -> string
(** The branch checked out in the repo's working tree. *)

val default_branch : repo -> string option
(** The default branch of the remote [origin], from [refs/remotes/origin/HEAD],
    which [git clone] sets. [None] when that isn't set. *)

val resolve_branch : repo -> string -> Oid.t option
(** The commit a local branch points at, if the branch exists. *)

type base_heads = {
  local : Oid.t;  (** The local branch. *)
  upstream : Oid.t option;
      (** Its upstream, such as [origin/main], as last fetched; [None] when none
          is configured or its ref doesn't exist. *)
  tip : Oid.t option;
      (** Whichever of the two has every commit of the other; [None] when each
          has commits the other lacks. *)
}
(** Where a base branch points. Either may have commits the other lacks: the
    local branch when it has unpushed commits, the upstream when the local
    branch is out of date. A commit on either is on the base. *)

val base_heads : repo -> string -> base_heads option
(** Where a local branch and its upstream point, if the branch exists. Without a
    local branch of that name, where the remote-tracking branch does, such as
    [origin/main], which has no upstream. *)

val merge_base : repo -> base:string -> Oid.t -> Oid.t
(** Where a commit forked from the branch [base] or its upstream. *)

val head : repo -> Oid.t
(** The commit checked out in the repo's working tree. *)

val has_changes : repo -> bool
(** Whether files git tracks differ from the commit checked out, in its index or
    the working tree. *)

val tracked_files : repo -> Path.t list
(** The paths in git's index, from the root of the working tree. *)

val blob_at : repo -> Oid.t -> Path.t -> Blob_id.t option
(** The contents of a file at a commit, or [None] if the path isn't a file
    there. *)

val file : repo -> Oid.t -> Path.t -> file_version option
(** A file at a commit, or [None] if the path isn't a file there. Its [language]
    is from the commit's [.gitattributes]. *)

val file_lines : repo -> Oid.t -> Path.t -> string array option
(** The lines of a file at a commit, or [None] if it has no such file. *)

val commit_exists : repo -> Oid.t -> bool

val commit : repo -> Oid.t -> commit option
(** A commit, or [None] if the repository has no such commit. *)

type branch_head = { name : string; head : Oid.t }

val branches : repo -> branch_head list
(** The local branches, by name. *)

type checkout = {
  head : Oid.t;
  branch : string option;  (** [None] when [HEAD] is detached. *)
  repo : repo;  (** The worktree. *)
}

val checkouts : repo -> checkout list
(** What the repository's worktrees have checked out, without worktrees whose
    directory is gone. *)

type remote = { name : string; url : string }

val remotes : repo -> remote list

val is_ancestor : repo -> Oid.t -> of_:Oid.t -> bool
(** Whether a commit is [of_] or reachable from it. *)

(** {1 Pull requests} *)

type pull_request_base =
  | Branch of string
  | At of Oid.t
      (** Where the branch was when the pull request was merged or closed. Since
          then its head can be on the branch, and so have nothing that the
          branch lacks, or the branch can be gone. *)

val fetch_pull_request :
  repo -> int -> remote:string -> base:pull_request_base -> string -> Oid.t
(** Fetch a pull request's head by its ref, whose commit it returns, and its
    base, which it keeps for {!pull_request_merge_base}. For a [Branch] it
    updates the remote-tracking branch too. *)

val pull_request_merge_base : repo -> int -> Oid.t -> Oid.t
(** Where a commit of a pull request forked from the base that
    {!fetch_pull_request} last fetched for it. *)

val fetch_commits : repo -> remote:string -> Oid.t list -> Oid.t list
(** Fetch commits by their ids; those the remote doesn't have. Fails if it can't
    be reached. *)

val checked_out_pull_request : repo -> int -> Oid.t option
(** The head {!check_out_pull_request} last checked out for a pull request. *)

val check_out_pull_request :
  repo -> int -> branch:string -> worktree:Path.t -> Oid.t -> unit
(** Point [branch] at a pull request's head, in the worktree that has it checked
    out or, without one, in a new one at [worktree], unless something else is
    checked out there. Discards what the branch had, but fails rather than
    overwrite a file in the worktree that git doesn't track. *)

val ahead : repo -> base_heads -> Oid.t -> commit list
(** The commits reachable from a commit that aren't on the base, oldest first.
*)

type distance = {
  head : Oid.t;
  ahead : int;  (** How many commits {!ahead} lists. *)
  behind : int;
      (** How many commits on the base aren't reachable from [head]. *)
}

val distance : repo -> base_heads -> Oid.t -> distance
(** How far a commit is from the base. *)

val distances : repo -> base_heads -> Oid.t list -> distance list
(** {!distance} for each commit. For the heads of branches it takes one git
    process for them all, if the base has a [tip]. *)

val blob : repo -> Blob_id.t -> string option
(** A blob's contents, or [None] if the repository has no such blob. *)

val commits : repo -> from:Oid.t -> to_:Oid.t -> commit list
(** The commits reachable from [to_] but not [from], oldest first. *)

val commits_at : repo -> Oid.t list -> commit list
(** The commits with these ids, each once, in no particular order. *)

val diff : repo -> from:Oid.t -> to_:Oid.t -> diff
(** The changes from one commit to another, with renames found and three lines
    of context. What [.gitattributes] says of the files, on either side, is as
    committed in [to_]. *)

val renames : repo -> from:Oid.t -> to_:Oid.t -> (Path.t * Path.t) list
(** The files renamed between two commits, old path and new, as git finds
    renames by default. *)

val diff_hunks :
  repo ->
  from:Oid.t ->
  to_:Oid.t ->
  from_path:Path.t ->
  to_path:Path.t ->
  Hunk_span.t list
(** The hunks of one file's diff between two commits, without context lines, in
    order: from [from_path] to [to_path], which differ when it was renamed. A
    deleted file's diff removes every line. *)
