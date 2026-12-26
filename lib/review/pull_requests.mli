(** Reviews of pull requests, each of a local branch that has the pull request's
    head, in a worktree of its own, with a copy of what is published on its
    forge. *)

open Model
open Types

val open_ : Session.t -> forge_kind -> int -> review
(** Ask a forge for a pull request by number, then {!check_out} it. *)

val check_out : Session.t -> forge_kind -> Yojson.Safe.t -> review
(** Fetch the pull request a forge described, check it out and open a review of
    it by its author. If it has an open review, bring that up to date instead.
    Fails rather than lose commits or changes someone made in its worktree. *)

val sync : Session.t -> Review_id.t -> unit
(** Ask the forge again about a review's pull request, then {!update} it. *)

val update : Session.t -> Review_id.t -> forge_kind -> Yojson.Safe.t -> unit
(** Bring a review up to date with what a forge said of its pull request: its
    head, what is published on it, and whether it has been closed since the last
    time. If someone's commits or changes in its worktree keep it from the new
    head, it fails once the rest is up to date. *)

val sync_published : Session.t -> Review_id.t -> unit
(** As {!sync}, but it doesn't fail if the worktree can't have the new head. *)

val clear_published :
  Storage.Store.tx -> Review_id.t -> Storage.Store.Forge_drafts.row -> unit
(** Clear what was drafted here of a draft that a forge has published, except
    the state changes. For the operations alone. *)

val live : Session.t -> Review_id.t list
(** The reviews of pull requests that aren't closed. *)
