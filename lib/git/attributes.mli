(** What [.gitattributes] says of a file, in the attributes GitHub reads. *)

type t = {
  generated : bool;  (** [linguist-generated] *)
  language : string option;  (** [linguist-language], as written. *)
}

val names : string list
(** The attributes to ask [git check-attr] for. *)

val parse : string -> Path.t -> t
(** Looks a path up in the output of [git check-attr -z], which must have been
    asked for {!names} of it. *)
