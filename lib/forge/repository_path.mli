(** Where a repository is on its forge: [acme/widgets], or with GitLab's nested
    groups, [acme/tools/widgets]. *)

type t

val of_string : string -> t

val is_at : url:string -> t -> bool
(** Whether a git remote's URL is the repository's, whatever its host, which may
    be an alias from the SSH config. Ignores case, as forges do. *)
