(** What [git nit serve] does to keep reviews indexed: it runs the index command
    on the head of each open or approved review, in the worktree that has its
    branch checked out. *)

type t

val create : Core.env -> t
(** Fails if the index command of [env]'s own working tree, or the answer to it,
    can't be read. *)

val run : t -> clock:_ Eio.Time.clock -> 'a
(** Check every 2 s for heads with no index, and index them one at a time, until
    cancelled. Failures are logged as warnings, never raised.

    A head waits while its worktree has uncommitted changes, or while nobody has
    allowed the command. One whose command ran and failed isn't tried again.
    What the command prints goes to [git-nit-index.log] in the git directory the
    worktrees share. *)
