include module type of Stdlib.Fun

val memo :
  (module Hashtbl.HashedType with type t = 'a) -> ('a -> 'b) -> 'a -> 'b
(** [memo (module Key) f] is [f], but remembers its results, so [f] runs once
    for each argument, or again if it raised. Each call of [memo] starts with
    none: name the result and reuse it. *)
