(** The web UI's keys: a default for every action, and git config's [nit.keys]
    section over them. Pure. *)

open Model
open Types

val default : Key_action.t -> key

val parse : string option -> (key, Error.key_problem) result
(** A key as git config gives it: modifiers joined by [+] to one character or a
    key's name, such as [j], [?], [ctrl+k] or [shift+enter]. Modifiers and names
    may be in any case; a character is as typed. A space is the space key. *)

val keymap : Git.config_entry list -> keymap
(** Every action with the key the settings give it, or its default; the last
    setting of an action wins. Raises {!Error.Error} on a setting that names no
    action or no key, or when two actions end up with the same key. *)
