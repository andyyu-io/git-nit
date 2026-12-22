(** The operations of git-nit, shared by the CLI and the web server.

    Every operation acts as one person, the environment's actor, and raises
    {!Error.Error} when the request breaks a rule. Writes happen in one
    immediate transaction, so concurrent callers see each operation whole or not
    at all. Any operation on a review first records a new revision if the
    review's branch has moved. *)

open Model
open Storage
open Types

type env

val with_env :
  Eio_unix.Stdenv.base ->
  last_migration:Migrator.last ->
  dir:string ->
  actor:Identity.t ->
  (env -> 'a) ->
  'a
(** Run as [actor] with the repository containing [dir] and its database. *)

val actor : env -> author
(** Who the operations act as. Each operation that records something the actor
    does (requesting, drafting, submitting, closing) records the kind they act
    as the first time their name acts, and fails with
    {!Error.Author_kind_mismatch} if the name acted as the other kind before. *)

val acting_as : env -> author -> env
(** The same repository and database, acting as another author: the web UI
    requests a review on an agent's behalf this way. *)

val authors : env -> author list
(** Every name that has acted, with the kind it acts as, by name. *)

(** {1 Reviews} *)

val request :
  env ->
  ?head:string ->
  title:string ->
  body:string ->
  base:string ->
  unit ->
  review
(** Open a review of [head], by default the branch checked out in the
    repository's working tree. *)

val list : env -> Review_state_kind.t option -> review_summary list
val show : env -> Review_id.t -> review_detail
val threads : env -> Review_id.t -> Thread_state.t option -> thread list

val close : env -> Review_id.t -> review
(** By the author or a reviewer, while the review is open or approved. *)

(** {1 Drafts}

    Each person builds a draft of entries on a review: new threads, replies and
    state changes. Only they see it. {!submit} applies the entries in order and
    publishes them as one batch; until then threads and comments show only what
    has been published. Every entry is checked when it is drafted. *)

val draft : env -> Review_id.t -> draft
(** The actor's draft, each new thread with where its lines are now. *)

val comment : env -> Review_id.t -> New_thread.t -> draft_entry
(** Draft a thread on lines of the latest revision. It gets its number when
    submitted. *)

val reply :
  env ->
  Review_id.t ->
  Thread_no.t ->
  body:string ->
  suggestion:string option ->
  draft_entry
(** Draft a comment on a published thread. *)

val set_state :
  env ->
  Review_id.t ->
  Thread_no.t ->
  Thread_state.t ->
  body:string option ->
  draft_entry
(** Draft moving a thread to a state, with an optional comment. Only the author
    marks a thread addressed, as of the latest revision; only a reviewer
    resolves or reopens one. *)

val thread : env -> Review_id.t -> Thread_no.t -> thread
(** One thread, as the actor sees it. *)

val edit : env -> Review_id.t -> Draft_entry_id.t -> body:string -> draft_entry
(** Replace the text of one entry in the actor's draft; the old text isn't kept.
    What is submitted can't be edited. *)

val discard : env -> Review_id.t -> Draft_entry_id.t -> draft
(** Remove one entry from the actor's draft; the draft left. *)

val submit : env -> Review_id.t -> Verdict.t -> body:string option -> submitted
(** Apply the actor's draft and publish it as one batch. Never fails because
    someone else acted first: a state change the thread can no longer make is
    reported as a conflict, with who made the change it conflicts with, and its
    comment is still posted. A change to the state the thread is already in
    counts as applied. Approving or requesting changes is for reviewers only. *)

(** {1 Viewed files}

    Each person marks files of a review's diff as viewed. A mark keeps the
    file's path and the old and new blobs of the diff they saw, as the caller
    gives them; whoever shows a diff counts a file as viewed while it has those
    blobs. Nothing checks them against the review's diff. *)

val viewed : env -> Review_id.t -> viewed_files
(** The files the actor has marked viewed in the review. *)

val mark_viewed : env -> Review_id.t -> viewed_file -> viewed_files
(** Mark a file viewed with the blobs it was seen with, replacing any earlier
    mark of its path; the files viewed now. *)

val unmark_viewed : env -> Review_id.t -> string -> viewed_files
(** Take back the actor's mark on a path, if they made one; the files viewed
    now. *)

(** {1 Code} *)

val commits : env -> from:Oid.t -> to_:Oid.t -> commit list
(** The commits after [from] up to [to_], oldest first. *)

val diff : env -> from:Oid.t -> to_:Oid.t -> diff
(** What changed from one commit to another. *)

val blob : env -> Blob_id.t -> string
(** A file's contents. *)

val commit : env -> Oid.t -> commit
(** One commit. *)

val file : env -> Oid.t -> string -> file_version
(** A file at a commit, by its path from the repository's root. *)

(** {1 Branches}

    Each branch is compared with its base: the base of its live review, or else
    {!default_base}. *)

val default_base : string
(** The branch a review merges into unless it names another. *)

val branches : env -> branch list
(** The local branches, the most recently committed first. *)

val branch : env -> string -> branch_detail
(** A local branch, by name, with its commits that aren't on its base. *)

(** {1 The web UI} *)

val keymap : env -> keymap
(** The web UI's keys, as git config sets them for the repository over the
    defaults. *)

val themes : env -> themes
(** The web UI's themes, as git config sets them for the repository over the
    defaults. *)

val stored_port : env -> Port.t option
(** The port the web UI is served on, set in git config's {!Port.setting} by an
    earlier {!store_port} or by hand. Fails with {!Error.Invalid_port} if it
    isn't a port. *)

val repository : env -> repository
(** The repository the operations act on, as the web API names it. *)

val store_port : env -> Port.t -> unit
(** Set {!Port.setting} in the repository's own git config, so the web UI is
    served at the same address each time. *)

(** {1 The index command} *)

val index_command : env -> Index_command.t option
(** The command in the working tree's {!Index_command.file}, if it sets one. *)

val index_command_at : env -> Oid.t -> Index_command.t option
(** The command in a commit's {!Index_command.file}, if it sets one. *)

val index_approved : env -> Index_command.t -> bool option
(** Whether the command may run here, or [None] if nobody has said. *)

val approve_index_command : env -> approved:bool -> Index_command.t
(** Say whether the working tree's command may run, in the repository's own git
    config, which its worktrees share; the command. *)

type indexed = {
  commit : Oid.t;
  files : int;  (** Of the repository's, those in the index. *)
  occurrences : int;  (** Of symbols in them. *)
}

val index : env -> log:Command.output -> indexed
(** Run the working tree's command, which must be allowed, and store the SCIP
    files it writes to {!Index_command.out_dir_variable} as the index of the
    commit checked out, in place of any it has. What the command prints goes to
    [log]. If anything fails or is cancelled, nothing is stored. *)

val has_index : env -> Oid.t -> bool

val require_commit : env -> Oid.t -> unit
(** Fail with {!Error.Commit_not_found} unless the repository has the commit. *)

type checkout = {
  commit : Oid.t;  (** The branch's head. *)
  worktree : string;  (** The worktree's root. *)
  env : env;  (** The caller's, in the worktree. *)
}
(** A worktree with a review's branch checked out. *)

val review_checkouts : env -> checkout list
(** The worktrees with the branch of an open or approved review checked out. *)

val has_changes : env -> bool
(** Whether files git tracks have uncommitted changes in the working tree. *)

val live_branch_at : env -> Oid.t -> string option
(** The branch of an open or approved review that points at a commit, if any. *)

val locate :
  env ->
  Oid.t ->
  Symbol_query.t ->
  path:string ->
  code_position ->
  location list
(** What a commit's index knows about the symbol at a position in a file, by
    path, then position; nothing if there is no symbol there. Fails with
    {!Error.Commit_not_indexed} if the commit has no index.

    A definition is where the symbol is defined, or declared if the index has no
    definition. References are uses only, including those of symbols the indexer
    says are referenced together. An implementation is the definition of a
    symbol that implements this one. *)

val names : env -> Oid.t -> path:string -> code_range list
(** The names in a file at a commit that a query of {!locate} finds something
    for, by position, each once: not those the index doesn't know, such as a
    library's. Fails with {!Error.Commit_not_indexed} if the commit has no
    index. *)

(** {1 Events} *)

val pending_events : env -> Review_id.t -> event list
(** What others published on the review since the actor last looked; moves the
    actor's cursor past it. *)

val events_since : env -> Event_seq.t -> limit:int -> event_page
(** Up to [limit] events on any review after a position, the actor's own
    included. Leaves the actor's read cursor alone. [limit] must be at least 1.
*)

val latest_event : env -> event_page
(** No events, as of the log's last position: where to start reading from. *)

val sync_reviews : env -> unit
(** Record a new revision of each review whose branch has moved. *)

type watch_mode =
  | Follow  (** Until the review is closed. *)
  | Once  (** Until the first non-empty set of events. *)

val watch : env -> Review_id.t -> watch_mode -> (event -> unit) -> unit
(** Hand each event to the callback as others publish it. *)
