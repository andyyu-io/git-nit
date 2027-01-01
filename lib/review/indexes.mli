(** The code indexes of the repository's commits: the project's command that
    makes them, whether it may run, and what they know. *)

open Model
open Types

(** {1 The index command} *)

type command =
  | From_file of index_command_source
      (** Set in a worktree's {!Index_command.path}. *)
  | From_git_config of Index_command.t
      (** Set as {!Index_command.config_setting}. *)

val command_line : command -> Index_command.t

val command : Session.t -> command option
(** The command in the working tree's {!Index_command.path}, or in git config if
    the working tree has no such file. *)

val require_command : Session.t -> command
(** As {!command}, but fails with {!Error.No_index_command}. *)

val command_or : fallback:Session.t -> Session.t -> command option
(** The command in the working tree's {!Index_command.path}, or [fallback]'s
    {!command} if the working tree has no such file. *)

val has_command_at : Session.t -> Oid.t -> bool
(** Whether a commit's {!Index_command.path} sets a command or, if the commit
    has no such file, whether the working tree has a {!command}. *)

val approved : Session.t -> Index_command.t -> bool option
(** What was answered for a command in an {!Index_command.path}, or [None] if
    nobody has said. *)

type permission =
  | Allowed
  | Denied of index_command_source
  | Unanswered of index_command_source

val permission : Session.t -> command -> permission
(** Whether the command may run here. One in git config always may: a clone
    doesn't bring it, so whoever uses the repository set it. *)

val approve_command : Session.t -> approved:bool -> Index_command.t
(** Say whether the command in the working tree's {!Index_command.path} may run,
    in the repository's own git config, which its worktrees share; the command.
    Fails with {!Error.Index_command_in_git_config} for one set there. *)

type setup = {
  command : Index_command.t;
  git_config : string;  (** The shell command that sets it in git config. *)
}

val suggest_command : Session.t -> setup
(** A command that indexes the projects git tracks in the working tree, by the
    files their languages have at a project's root. It sets nothing. Fails with
    {!Error.No_projects_found}, or with {!Error.Index_command_file_exists} if
    the working tree has an {!Index_command.path}. *)

val apply_setup : Session.t -> setup -> command
(** Set the command in the repository's own git config, which its worktrees
    share, in place of any there; the command as it is now set. *)

type indexed = Navigation.Indexing.indexed = {
  commit : Oid.t;
  files : int;
  occurrences : int;
  errors : index_errors option;
}

val run : Session.t -> command -> log:_ Eio.Flow.sink -> indexed
(** {!Navigation.Indexing.run} in the working tree with a command, which must be
    allowed. *)

val exists : Session.t -> Oid.t -> bool

val errors : Session.t -> Oid.t -> index_errors option
(** {!Navigation.Lookup.errors} in this repository. *)

type checkout = {
  commit : Oid.t;
  review : Review_id.t option;  (** The open review of the branch, if any. *)
  worktree : Path.t;  (** The worktree's root. *)
  session : Session.t;  (** The caller's, in the worktree. *)
}
(** A commit checked out in a worktree. *)

val checkouts : Session.t -> checkout list
(** What each worktree has checked out. *)

val in_use : Session.t -> Oid.t list
(** The commits whose indexes are kept, in order: those checked out in a
    worktree, and the base and head of each snapshot of an open review. *)

val delete_unused : Session.t -> unit
(** Delete the indexes of commits that aren't {!in_use}. *)

val has_changes : Session.t -> bool
(** Whether files git tracks have uncommitted changes in the working tree. *)

val locate :
  Session.t ->
  Oid.t ->
  Symbol_query.t ->
  encoding:Position_encoding.t ->
  path:Path.t ->
  code_position ->
  location list
(** {!Navigation.Lookup.locate} in this repository, with the position asked
    about and those found counted in [encoding]. Fails with
    {!Error.File_not_found} if the commit has no such file and, unless
    [encoding] is what the index has, UTF-16, with {!Error.Name_outside_file} if
    a name found is not in its file. *)

val hover :
  Session.t ->
  Oid.t ->
  encoding:Position_encoding.t ->
  path:Path.t ->
  code_position ->
  symbol_docs list
(** {!Navigation.Lookup.hover} in this repository, at a position counted in
    [encoding]. Fails with {!Error.File_not_found} if the commit has no such
    file. *)

val reading_order : Session.t -> from:Oid.t -> to_:Oid.t -> Path.t list
(** The paths of the files that differ between two commits, the new path for a
    rename, in {!Navigation.Reading_order.sort}'s order by what they use at
    [to_]. Fails with {!Error.Commit_not_indexed} if [to_] has no index. *)

val names : Session.t -> Oid.t -> path:Path.t -> file_names
(** The names in a file at a commit that a query of {!locate} finds something
    for, by position, each once: not those the index doesn't know, such as a
    library's. Fails with {!Error.File_not_found} if the commit has no such
    file, and with {!Error.Commit_not_indexed} if it has no index. *)
