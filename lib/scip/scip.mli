(** SCIP files, in which indexers write where a project's symbols occur:
    https://github.com/sourcegraph/scip. {!Scip_proto} is the format itself. *)

open Model
open Types

type symbol =
  | Global of string  (** The same symbol wherever the index has the name. *)
  | Local of string  (** A symbol of the one document it is in. *)

type occurrence = {
  line : Line.t;
  start_character : Col.t;  (** In UTF-16 code units. *)
  end_character : Col.t;  (** Just after it. *)
  symbol : symbol;
  role : Symbol_role.t;
}
(** A symbol's name. SCIP allows one to span lines, but {!read} leaves those
    out: a name is on one line in practice, and storing only that makes it quick
    and simple to find what is at a position. *)

type relationship = {
  symbol : symbol;
  relation : Symbol_relation.t;
  other : symbol;
}

type description = { symbol : symbol; docs : symbol_docs }

type document = {
  path : Path.t;  (** From the repository's root. *)
  occurrences : occurrence list;  (** Without duplicates. *)
  relationships : relationship list;
      (** Of the symbols it defines, without duplicates. *)
  descriptions : description list;
      (** Of the symbols it defines that have any. *)
  error : string option;
      (** The first error its indexer found in it, if any: names in it may be
          missing. *)
}

val read :
  root:Path.t ->
  tracked:(Path.t -> bool) ->
  load:(Path.t -> string) ->
  string ->
  (document list, Error.scip_problem) result
(** The documents in a SCIP file with these contents, of those that are
    [tracked] files of the repository at [root]. Tracked and loaded paths are
    from [root]. *)

val role_bits : Symbol_role.t -> int32
(** What a SCIP occurrence with this role has as its [symbol_roles]. *)
