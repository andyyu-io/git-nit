(** What [git nit serve] does to keep reviews of pull requests up to date with
    their forges. *)

open Model
open Types

type t

val create : Session.t -> t

val view : t -> Review_id.t -> unit
(** Say that someone has a review's page open, which lasts a few seconds. *)

val run : t -> 'a
(** Sync each live review of a pull request at once, and then every 15 s while
    its page is open and every minute while it isn't, until cancelled. Failures
    are logged as warnings, never raised. *)

val is_due : now:float -> viewed:float option -> synced:float option -> bool
(** Whether to sync a review, by when it was last viewed and synced, in seconds.
*)
