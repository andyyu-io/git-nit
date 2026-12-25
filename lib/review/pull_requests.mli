(** Reviews of pull requests, each of a local branch that has the pull request's
    head, in a worktree of its own. *)

open Model
open Types

val open_ : Session.t -> forge_kind -> int -> review
(** Ask a forge for a pull request by number, then {!check_out} it. *)

val check_out : Session.t -> Forge.Provider.details -> review
(** Fetch a pull request, check it out and open a review of it by its author. If
    it has an open review, bring that up to date instead. Fails rather than lose
    commits or changes someone made in its worktree. *)
