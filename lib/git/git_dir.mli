val args : Path.t -> string list
(** The options that run git on a repository from its git directory, with no
    working tree: it works while any worktree is gone, even the one git-nit
    started in, and git refuses most commands that need a working tree. *)
