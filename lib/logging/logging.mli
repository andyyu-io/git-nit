(** What every layer logs with: a [Logs] source for each, facts as typed fields,
    and one line on stderr for each log, as text or JSON.

    A log says what happened in the same words each time, with what it's about
    in its fields. [Info] is for what changed, [Debug] for how. What people
    wrote, such as the text of a comment, is never logged. *)

val source : string -> doc:string -> (module Logs.LOG)
(** The functions to log from one part of the program. *)

(** {1 Fields} *)

val field : string -> doc:string -> ('a -> Yojson.Safe.t) -> 'a Logs.Tag.def
(** A tag that keeps its type in JSON. Fails on the names every line has:
    [time], [level], [source] and [message]. *)

val string : string -> doc:string -> string Logs.Tag.def
val int : string -> doc:string -> int Logs.Tag.def
val path : string -> doc:string -> Fs.Path.t Logs.Tag.def

val duration : Mtime.Span.t Logs.Tag.def
(** How long something took, as [duration_us]. *)

val error : exn Logs.Tag.def
(** The exception something failed with. *)

val stopwatch : unit -> unit -> Mtime.Span.t
(** Starts timing; what it returns gives the time since. *)

val with_fields : Logs.Tag.set -> (unit -> 'a) -> 'a
(** Adds fields to everything logged by a function and the fibers it starts.
    Only inside an Eio event loop. *)

(** {1 Output} *)

type format =
  | Text  (** For people: the message, then [name=value] for each field. *)
  | Json  (** One object a line, with the fields beside the message. *)

val setup : ?write:(string -> unit) -> format -> Logs.level option -> unit
(** Send logs at a level and above to [write], one line at a time: stderr unless
    given. The libraries we use are held to warnings, since at lower levels they
    log each connection and the text of requests. *)
