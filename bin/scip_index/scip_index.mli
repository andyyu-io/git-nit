(** Writes a code index as a SCIP file. *)

exception Unwritable of Path.t * Eio.Exn.err

val write :
  Fs.t ->
  Path.t ->
  tool:string ->
  version:string ->
  root:Path.t ->
  Indexer.Code_index.t ->
  unit
(** Of the repository in [root], as made by the command [tool]. A symbol is
    named by where it is defined, so it means nothing in another index. A
    declaration is a forward definition of the symbol it declares. Raises
    {!Unwritable}. *)
