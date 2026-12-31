(** Which lines of a file a diff shows. Pure. *)

open Model
open Types

val has : context:int -> Hunk_span.t list -> Side.t -> Line_range.t -> bool
(** Whether one hunk of the diff with this many lines of context shows all of
    these lines. The hunks given are the file's, in order, without context. *)
