include module type of Stdlib.String

val strip_prefix : prefix:string -> string -> string option
(** What follows [prefix], or [None] if the string doesn't start with it. *)
