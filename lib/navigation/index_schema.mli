(** The schema of the code indexes' database. *)

val ensure : Storage.Db.t -> unit
(** Give the database this schema. One made with any other is emptied first.
    Nothing is written if it has the schema already. *)
