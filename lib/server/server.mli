(** The web API: JSON over HTTP on localhost, one route per operation of
    {!Review}, acting as the server's actor, and the web UI's files at every
    other path. Requests must name the server's own address in [Host], and, when
    a browser sends [Origin], come from its own pages. *)

open Model
open Review
module Listener = Listener

val run :
  Session.t ->
  clock:_ Eio.Time.clock ->
  auto_index:Auto_index.t ->
  auto_sync:Auto_sync.t ->
  keymap:Types.keymap ->
  themes:Types.themes ->
  ?stop:unit Eio.Promise.t ->
  _ Eio.Net.listening_socket ->
  unit
(** Serve requests on a socket bound to localhost until [stop] resolves, with
    the keys {!Settings.keymap} and the themes {!Settings.themes} read for the
    web UI. *)
