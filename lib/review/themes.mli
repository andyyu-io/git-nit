(** The web UI's themes: GitHub's by default, and git config's [nit.theme]
    section over them. Pure. *)

open Model
open Types

val builtin : (Theme_name.t * theme) list
(** The themes git-nit comes with, by name. *)

val default : themes

val themes : Git.config_entry list -> themes
(** The theme the settings give each appearance, or its default: one git-nit
    comes with, or one of the user's own, which a section [nit.theme.<name>]
    makes by changing colours of its base, or of the appearance's default if it
    names none. The last setting of each variable wins. Raises {!Error.Error} on
    a setting that names no appearance, theme or colour, and on a theme of the
    user's own with the name of one git-nit comes with, even if no appearance
    uses it. *)
