(** What an offset in a line counts. *)
type t =
  | Utf8  (** Bytes. *)
  | Utf16  (** Two-byte units, as JavaScript and language servers count. *)
  | Utf32  (** Characters. *)

val to_utf16 : t -> string -> int -> int option
(** An offset in a line of UTF-8 text, counted in UTF-16 instead, if there is a
    character there or it is the line's end. *)
