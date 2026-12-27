(** What [.gitattributes] says of a file, in the attributes GitHub reads. *)

type t = {
  generated : bool;  (** [linguist-generated] *)
  language : string option;  (** [linguist-language], as written. *)
}

val names : string list
(** The attributes to ask [git check-attr] for. *)

val command : Model.Types.Oid.t -> string list
(** The git command that reads paths, each ended by a NUL, and prints {!names}
    of each as committed. *)

val parse : string -> Path.t -> t
(** Looks a path up in the output of [git check-attr -z], which must have been
    asked for {!names} of it. *)
