(** A line at the bottom of the terminal, on stderr, rewritten in place. *)

type t

val create : unit -> t
(** Shows nothing yet. *)

val show : t -> string -> unit
(** Replace what is shown. The text must fit on one row of the terminal. *)

val clear : t -> unit

val print_above : t -> string -> unit
(** Print a line to stderr, keeping what is shown below it. *)
