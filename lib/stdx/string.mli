include module type of Stdlib.String

val strip_prefix : prefix:string -> string -> string option
(** What follows [prefix], or [None] if the string doesn't start with it. *)

val lines : string -> string list
(** The lines of a text, without their newlines. A newline at the end starts no
    further line, so an empty text has none. *)
