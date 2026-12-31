(** Running a program and reading all it prints. *)

type output = {
  code : int option;  (** [None] if a signal ended it. *)
  out : string;
  err : string;
}

val run : ?stdin:string -> _ Eio.Process.mgr -> string list -> output
(** [stdin] is what it reads; without it, ours. *)
