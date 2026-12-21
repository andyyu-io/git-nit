(** The web API: JSON over HTTP on localhost, one route per {!Core} operation,
    acting as the server's actor, and the web UI's files at every other path.
    Requests must name the server's own address in [Host], and, when a browser
    sends [Origin], come from its own pages. *)

val url : _ Eio.Net.listening_socket -> string
(** Where a socket bound to localhost is served. *)

val run :
  Core.env ->
  clock:_ Eio.Time.clock ->
  keymap:Types.keymap ->
  ?stop:unit Eio.Promise.t ->
  _ Eio.Net.listening_socket ->
  unit
(** Serve requests on a socket bound to localhost until [stop] resolves, with
    the keys {!Core.keymap} read for the web UI. *)
