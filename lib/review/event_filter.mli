(** Which of a review's events to watch for: a query in query-json's language,
    which is close to jq's, on an event's JSON, such as [.kind != "resolved"].
*)

open Model
open Types

type t

val everything : t

val parse : string -> (t, string) result
(** Or what is wrong with the query's syntax. *)

val passes : t -> watch_event -> bool
(** Whether the query gives anything but [false] and [null], as for jq's
    [select]. Fails with {!Error.Event_filter_failed} if the query fails on the
    event, as it does on a field the event lacks unless written [.field?]. *)

val pp : Format.formatter -> t -> unit
