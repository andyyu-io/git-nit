(** The web API: JSON over HTTP on localhost, one route per operation of
    {!Review}, acting as the server's actor, and the web UI's files at every
    other path. Requests must name the server's own address in [Host], and, when
    a browser sends [Origin], come from its own pages. *)

open Model
open Review

type 'tag bound =
  | Listening of 'tag Eio.Net.listening_socket_ty Eio.Resource.t
  | Served_already of string
      (** git-nit already serves the same repository on the port, at this URL.
      *)

val listen_free :
  sw:Eio.Switch.t ->
  [> 'tag Eio.Net.ty ] Eio.Resource.t ->
  'tag Eio.Net.listening_socket_ty Eio.Resource.t
(** A socket on 127.0.0.1 at any free port. *)

val listen :
  sw:Eio.Switch.t ->
  [> ([> `Generic ] as 'tag) Eio.Net.ty ] Eio.Resource.t ->
  clock:_ Eio.Time.clock ->
  Session.t ->
  Types.Port.t ->
  'tag bound
(** A socket on 127.0.0.1 at a port. If the port is taken, asks what holds it
    for the repository it serves, waiting up to 2 s: the URL of a git-nit server
    of the same git common dir as [session]'s, else {!Error.Port_in_use}. *)

val port : _ Eio.Net.listening_socket -> Types.Port.t
(** The port a socket bound to localhost listens on. *)

val url : _ Eio.Net.listening_socket -> string
(** Where a socket bound to localhost is served. *)

val run :
  Session.t ->
  clock:_ Eio.Time.clock ->
  auto_index:Auto_index.t ->
  keymap:Types.keymap ->
  themes:Types.themes ->
  ?stop:unit Eio.Promise.t ->
  _ Eio.Net.listening_socket ->
  unit
(** Serve requests on a socket bound to localhost until [stop] resolves, with
    the keys {!Settings.keymap} and the themes {!Settings.themes} read for the
    web UI. *)
