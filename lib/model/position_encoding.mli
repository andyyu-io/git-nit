(** What a position's [character] counts, by the names the language server
    protocol has for them. *)
type t =
  | Utf8  (** Bytes. *)
  | Utf16  (** Two-byte units, as JavaScript and language servers count. *)
  | Utf32  (** Characters. *)

val all : t list
val to_string : t -> string

val convert :
  from:t ->
  to_:t ->
  string array ->
  Api_t.code_position ->
  Api_t.code_position option
(** A position in a file with these lines of UTF-8 text, counted in another
    encoding, if there is a character there or it is the line's end. *)
