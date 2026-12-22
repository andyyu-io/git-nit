(** What the CLI prints on stdout: each result as JSON for programs or as text
    for people. *)

open Model
open Review
open Types

type format =
  | Text  (** {!Text}'s printers. *)
  | Json  (** One line for each result, in the types of [api.atd]. *)

val format : format Cmdliner.Term.t
(** The [-o] option: without it, text when stdout is a terminal and JSON when it
    isn't. *)

val format_of_shell_command : format Cmdliner.Term.t
(** The [-o] option of a command whose text is a shell command: without it, text
    wherever stdout goes, so that a shell can evaluate it. *)

type 'a t
(** A kind of result, and how it is printed in either format. *)

val print : format -> 'a t -> 'a -> unit

val print_error : format -> Error.t -> unit
(** JSON goes to stdout and text to stderr. *)

val reviews : review_summary list t
val review : review t
val review_detail : review_detail t
val threads : thread list t
val draft : draft t
val draft_entry : draft_entry t
val submitted : submitted t
val event : event t
val serving : serving t
val index_approval : Text.index_approval t
val index_setup : Indexes.setup t
val indexed : Indexes.indexed t
