(** What the CLI prints for people: each result as short plain text, over as
    many lines as it needs. *)

open Model
open Review
open Types

type 'a printer = Format.formatter -> 'a -> unit

type index_approval = { command : Index_command.t; approved : bool }
(** Whether a project's index command may run, as someone just said. *)

type index_command = {
  command : Indexes.command;
  permission : Indexes.permission;
}
(** The command that indexes the working tree, and whether it may run. *)

val reviews : review_summary list printer
val review : review printer
val review_detail : review_detail printer
val threads : thread list printer
val thread : thread printer
val draft : draft printer
val draft_entry : draft_entry printer
val submitted : submitted printer
val watch_event : watch_event printer
val serving : serving printer
val index_approval : index_approval printer
val index_command : index_command printer

val index_setup : Indexes.setup printer
(** Only the shell command, to copy or run. *)

val indexed : Indexes.indexed printer
val locations : location list printer
val hover : symbol_docs list printer
val error : Error.t printer
