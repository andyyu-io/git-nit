(** Reads the SCIP files that indexers write. *)

open Storage

val read :
  root:string ->
  tracked:(string -> bool) ->
  load:(string -> string) ->
  name:string ->
  string ->
  Index_store.document list
(** The documents in the SCIP file [name] with these contents, of those that are
    [tracked] files of the repository at [root]. Tracked and loaded paths are
    from [root]. Fails with {!Error.Invalid_scip_file}. *)
