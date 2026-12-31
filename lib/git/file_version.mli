open Model
open Types

val parse : mode:string -> blob:string -> Path.t -> file_version option
(** A file as git prints its mode and blob, or [None] for mode [000000], which
    stands for no file. It has no [language], which git doesn't print there. *)
