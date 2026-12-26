(** Where each review's published contents are kept. *)

open Storage

val of_review : Store.Reviews.row -> (module Published.S)
