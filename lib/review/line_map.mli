(** Following lines of a file through a diff. Pure. *)

open Model
open Types

val follow : Hunk_span.t list -> Line_range.t -> Line_range.t option
(** Where lines of a diff's old side are on its new side: moved by the hunks
    above them, or [None] when a hunk changes them or adds lines between them.
    The hunks are a file's, in order, without context lines. *)
