(** What [git nit serve] does to keep reviews indexed: it runs the index command
    on the head of each open or approved review, in the worktree that has its
    branch checked out. A worktree without a [.git-nit] uses the one in the
    worktree serve runs in. *)

open Model
open Types

type t

val create : Core.env -> t
(** Fails if the index command of [env]'s own working tree, or the answer to it,
    can't be read. *)

val state : t -> Oid.t -> index_state
(** Whether a commit has an index now, whoever made it, and if not, why {!run}
    hasn't made one. Fails with {!Error.Commit_not_found}. *)

val default_poll_seconds : float
(** How often [git nit serve] checks for heads with no index. *)

val run : t -> Eio_unix.Stdenv.base -> poll_seconds:float -> 'a
(** Check every [poll_seconds] for heads with no index, and index them one at a
    time, until cancelled. Failures are logged as warnings, never raised.

    A head waits while its worktree has uncommitted changes, or while nobody has
    allowed the command. One whose command ran and failed isn't tried again.
    What the command prints goes to [git-nit-index.log] in the git directory the
    worktrees share. *)
