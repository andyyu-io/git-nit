include module type of struct
  include Stdlib.List
end

val fold : init:'acc -> ('acc -> 'a -> 'acc) -> 'a list -> 'acc
(** [fold_left] with the starting value first and the list last. *)

val last_opt : 'a list -> 'a option
(** The last item, or [None] of an empty list. *)
