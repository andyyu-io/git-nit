(** What happens on reviews, in the order it did. *)

open Model
open Types

val pending : Session.t -> Review_id.t -> watch_event list
(** What others published on the review since the actor last looked; moves the
    actor's cursor past it. *)

val since : Session.t -> Event_seq.t -> limit:int -> event_page
(** Up to [limit] events on any review after a position, the actor's own
    included. Leaves the actor's read cursor alone. [limit] must be at least 1.
*)

val latest : Session.t -> event_page
(** No events, as of the log's last position: where to start reading from. *)

type mode =
  | Follow  (** Until the review is closed. *)
  | Once  (** Until the first non-empty set of events. *)

val watch :
  ?filter:Event_filter.t ->
  Session.t ->
  Review_id.t ->
  mode ->
  (watch_event -> unit) ->
  unit
(** Hand each event to the callback as others publish it. The actor's cursor
    moves past a batch once the callback has returned for all of its events, so
    if it raises on one, they all come again. Events the filter leaves out are
    skipped for good, and don't end [Once]. On a review of a pull request there
    are only patchsets and the closing. *)
