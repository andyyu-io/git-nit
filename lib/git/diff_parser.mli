(** Reads what [git diff] prints. *)

open Model
open Types

val files : string -> file_diff list
(** The files in the output of [git diff --raw -p -z], without what
    [.gitattributes] says of them: none is [generated] or has a [language]. *)

val renames : string -> (Path.t * Path.t) list
(** The old and new paths in the output of
    [git diff --diff-filter=R --name-status -z]. *)

val hunk_spans : string -> Hunk_span.t list
(** The hunks in a patch, by their headers. *)
