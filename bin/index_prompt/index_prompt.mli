(** The question [git nit serve] asks in the terminal before a project's index
    command may run. *)

open Model
open Types

val ask :
  in_channel -> Format.formatter -> Index_command.t -> Index_answer.t option
(** Show the command and read an answer, [y] or [n], asking again until it is
    one of them. [None] if the input ends first. *)
