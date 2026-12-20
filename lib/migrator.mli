(** Schema migrations, each with an up and a down, applied one version at a time
    and recorded in an append-only log in the database.

    The log is replayed to find what is applied. An applied migration must still
    be in the code under the same name and with the same up, by checksum. While
    the last migration is being written it may be edited: with {!Mutable} the
    runner reverts it with the down it was applied with, then applies it again.
*)

type migration = {
  version : int;  (** 1, 2, …: its place in the list. *)
  name : string;  (** Kept in the log, to catch a renumbered migration. *)
  up : string;
      (** SQL that takes the schema from the version before to this. *)
  down : string;  (** SQL that undoes [up]. *)
}

type direction = Up | Down

type entry = {
  seq : int;  (** Position in the log. *)
  version : int;
  name : string;
  direction : direction;
  checksum : string;  (** Of the SQL that ran. *)
  down : string option;
      (** On an up: its down as it was when the up ran, so an edited migration
          can still be reverted. None on a down. *)
  applied_at : Ids.Time.t;
}

type step = {
  version : int;
  name : string;
  direction : direction;
  sql : string;
  checksum : string;
  down : string option;  (** What the log keeps; see {!entry}. *)
}

type problem =
  | Applied_out_of_order of { seq : int; version : int; current : int }
      (** An up in the log that isn't the next version. *)
  | Reverted_out_of_order of { seq : int; version : int; current : int }
      (** A down in the log that isn't the current version. *)
  | Missing_from_code of { version : int; name : string }
  | Renamed of { version : int; applied_as : string; in_code : string }
  | Edited of { version : int; name : string }
  | No_such_version of { target : int; latest : int }

val message : problem -> string

val json : problem -> Yojson.Safe.t
(** Its code as [problem], its facts, and its message. *)

(** Whether the code's last migration may have changed since it was applied. *)
type last = Frozen | Mutable

val checksum : string -> string
(** BLAKE2b-256 of the exact SQL, in hex. *)

val applied : entry list -> (entry list, problem) result
(** The ups the log leaves applied, oldest first. *)

val problems : entry list -> migration list -> problem list
(** How the applied migrations disagree with the code. *)

val plan :
  current:int -> target:int -> migration list -> (step list, problem) result
(** The steps from one version to another, one version at a time. *)

val revert_edited : entry list -> migration list -> step option
(** The step that reverts the latest applied migration with the down it was
    applied with, if it is the code's last migration and was edited since. *)

val run :
  Db.t -> last -> target:int -> migration list -> (unit, problem list) result
(** Bring the database to a version in one transaction. Nothing changes if there
    is a problem. *)
