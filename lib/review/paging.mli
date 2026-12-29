(** Cutting a list into pages. *)

type 'a t = {
  items : 'a list;
  last : 'a option;  (** The last item, if more come after it. *)
}

val with_one_more : int option -> int option
(** How many items to read for a page of so many, to know if more come after. *)

val first : int option -> 'a list -> 'a t
(** A page of the first so many, or of them all. *)
