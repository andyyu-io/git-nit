(** What every layer logs with: a [Logs] source for each, facts as typed fields,
    and one line on stderr for each log, as text or JSON.

    A log says what happened in the same words each time, with what it's about
    in its fields. [Info] is for what changed, [Debug] for how. What people
    wrote, such as the text of a comment, is never logged. *)

type field
(** A fact a log is about: a name and its value. *)

type log = ((string -> field list -> unit) -> unit) -> unit
(** Logs a message and its fields:
    [Log.info (fun m -> m "closed the review" [ Log.review id ])]. The function
    runs only if the level is on, so what it computes costs nothing otherwise.
*)

(** The functions to log from one part of the program. *)
module type SOURCE = sig
  val msg : Logs.level -> log
  val app : log
  val err : log
  val warn : log
  val info : log
  val debug : log
end

val source : string -> doc:string -> (module SOURCE)

(** {1 Fields} *)

val field : string -> doc:string -> ('a -> Yojson.Safe.t) -> 'a -> field
(** Declares a field, given its name and how to write its value as JSON. What it
    returns makes the field from a value. Fails on the names every line has:
    [time], [level], [source] and [message]. *)

val string : string -> doc:string -> string -> field
val int : string -> doc:string -> int -> field
val path : string -> doc:string -> Path.t -> field

val duration : Mtime.Span.t -> field
(** How long something took, as [duration_us]. *)

val error : exn -> field
(** The exception something failed with. *)

val stopwatch : unit -> unit -> Mtime.Span.t
(** Starts timing; what it returns gives the time since. *)

val with_fields : field list -> (unit -> 'a) -> 'a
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
