(** The web UI's themes: GitHub's by default, and git config's [nit.theme]
    section over them. Pure. *)

open Model
open Types

val default : themes

val themes : Git.config_entry list -> themes
(** The theme the settings give each appearance, or its default; the last
    setting of an appearance wins. Raises {!Error.Error} on a setting that names
    no appearance or no theme. *)
