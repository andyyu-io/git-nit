(** Makes a commit's code index with the project's own command. *)

open Model
open Types

type indexed = {
  commit : Oid.t;
  files : int;  (** Of the repository's, those in the index. *)
  occurrences : int;  (** Of symbols in them. *)
  errors : index_errors option;  (** What the indexers found wrong in them. *)
}

val run :
  Eio_unix.Stdenv.base ->
  Git.repo ->
  Index_command.t ->
  log:_ Eio.Flow.sink ->
  indexed
(** Run a command in the working tree and store the SCIP files it writes to
    {!Index_command.out_dir_variable} as the index of the commit checked out, in
    place of any it has. What the command prints goes to [log]. If anything
    fails, nothing is stored. Whether the command is allowed is for the caller
    to check. *)
