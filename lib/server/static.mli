(** The web UI's files, embedded in the binary. *)

val asset : string list -> Response.t
(** The file at a path, given as its segments. A path that names no file is one
    of the app's own pages, which index.html draws. *)
