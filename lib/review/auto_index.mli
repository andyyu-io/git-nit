(** What [git nit serve] does to keep reviews indexed: it runs the index command
    on the head of each open or approved review, and on each commit someone
    views, in a worktree that has it checked out. A worktree without a
    [.git-nit] uses the one in the worktree serve runs in or, if that has none
    either, git config's command. *)

open Model
open Types

type t

val create : Session.t -> t
(** Fails if the index command of [session]'s own working tree, or the answer to
    it, can't be read. *)

val state : t -> Oid.t -> index_state
(** Whether a commit has an index now, whoever made it, and if not, why {!run}
    hasn't made one. Fails with {!Error.Commit_not_found}. *)

val view : t -> Oid.t -> index_state
(** Ask for a commit someone is viewing to be indexed next, once the command
    running now has finished; its {!state} then. Views count until {!run} has
    next looked at them all, so a page asks again while it waits. *)

val log : t -> Oid.t -> from:int -> index_log
(** What the command printed when {!run} last ran it on a commit, from an offset
    in bytes, while it runs or after. Fails with {!Error.No_index_log} if it
    hasn't run on the commit, or has run on another since. *)

val default_poll_seconds : float
(** How often [git nit serve] checks for commits with no index. *)

val run : t -> Eio_unix.Stdenv.base -> poll_seconds:float -> 'a
(** Check every [poll_seconds], and at once when a commit is viewed, for commits
    with no index, and index them one at a time, until cancelled. Failures are
    logged as warnings, never raised.

    A commit waits while its worktree has uncommitted changes, or while nobody
    has allowed the command. One whose command ran and failed isn't tried again.
    What the command prints goes to [git-nit-index.log] in the git directory the
    worktrees share. *)
