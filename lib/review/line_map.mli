(** Following lines of a file through a diff. Pure. *)

open Model
open Types

(** What a diff did to lines of its old side. *)
type followed =
  | Unchanged of Line_range.t
      (** No hunk touches them; where they are on the new side, moved by the
          hunks above them. *)
  | Modified of Line_range.t
      (** A hunk changes some of them or adds lines between them; the lines in
          their place on the new side. Within a hunk that is a guess: as far
          into its new lines as they were into its old ones. *)
  | Deleted  (** All of them were removed, and nothing is in their place. *)

val follow : Hunk_span.t list -> Line_range.t -> followed
(** Where lines of a diff's old side are on its new side. The hunks are a
    file's, in order, without context lines. *)
