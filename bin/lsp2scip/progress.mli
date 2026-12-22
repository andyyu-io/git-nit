(** Shows how far indexing has got: on a terminal, a line rewritten in place;
    otherwise, or when logs are JSON, a log now and then. Nothing with [-q]. *)

open Indexer

val with_shown :
  Log_options.t -> Status_line.t -> ((Lsp_index.progress -> unit) -> 'a) -> 'a
(** Gives the function what to call with each progress, and clears the status
    line when it ends. *)
