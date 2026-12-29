(** The themes git-nit comes with, from the files in [themes/], which are built
    into the binary. *)

open Model
open Types

val all : (Theme_name.t * theme) list
(** By name. Each sets every colour: a file that doesn't, or sets another, fails
    as the program starts. *)
