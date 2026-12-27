(** A git command that stays running and answers one request after another. *)

type proc = Eio_unix.Process.mgr_ty Eio.Resource.t
type t

val make : sw:Eio.Switch.t -> proc -> string list -> t
(** Starts nothing: the first {!ask} does. The process ends with the switch. *)

val ask : t -> string -> (Eio.Buf_read.t -> 'a) -> 'a
(** Writes a request and reads its answer, of which the function must read
    everything. One fiber asks at a time, and isn't cancelled halfway. A process
    that has died is started again once. Fails with {!Error.Git_failed} if the
    new one dies too. *)

val stop : t -> unit
(** Ends the process, if it runs. The next {!ask} starts another. *)
