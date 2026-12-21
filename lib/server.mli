(** The web API: JSON over HTTP on localhost, one route per {!Core} operation,
    acting as the server's actor, and the web UI's files at every other path.
    Requests must name the server's own address in [Host], and, when a browser
    sends [Origin], come from its own pages. *)

val listen :
  sw:Eio.Switch.t ->
  [> 'tag Eio.Net.ty ] Eio.Resource.t ->
  Types.Port.t option ->
  'tag Eio.Net.listening_socket_ty Eio.Resource.t
(** A socket on 127.0.0.1 at a port, or any free one. Fails with
    {!Error.Port_in_use} if something else listens on the port. *)

val port : _ Eio.Net.listening_socket -> Types.Port.t
(** The port a socket bound to localhost listens on. *)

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
