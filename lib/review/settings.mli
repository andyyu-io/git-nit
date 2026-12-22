(** What git config sets for the web UI. *)

open Model
open Types

val keymap : Session.t -> keymap
(** The web UI's keys, as git config sets them for the repository over the
    defaults. *)

val themes : Session.t -> themes
(** The web UI's themes, as git config sets them for the repository over the
    defaults. *)

val stored_port : Session.t -> Port.t option
(** The port the web UI is served on, set in git config's {!Port.setting} by an
    earlier {!store_port} or by hand. Fails with {!Error.Invalid_port} if it
    isn't a port. *)

val store_port : Session.t -> Port.t -> unit
(** Set {!Port.setting} in the repository's own git config, so the web UI is
    served at the same address each time. *)
