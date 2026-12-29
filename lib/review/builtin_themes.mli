(** The themes git-nit comes with, from the files in [themes/], which are built
    into the binary. *)

open Model
open Types

val all : (Theme_name.t * theme) list
(** By name. A file that doesn't set every colour fails as the program starts.
*)
