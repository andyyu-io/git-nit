(** The options about logs, which both commands take. *)

val setup : env:string -> unit Cmdliner.Term.t
(** Sets up logging from [-v], [-q], [--verbosity] and [--log-format], or else
    from the variables [env] and [env] followed by [_FORMAT]. Apply it before a
    command's own terms, which run the command. *)

type t = {
  format : Logging.format;
  level : Logs.level option;  (** [None] logs nothing. *)
}

val setup_writing : write:(string -> unit) -> env:string -> t Cmdliner.Term.t
(** As {!setup}, with each line given to [write] rather than stderr, and says
    what was chosen. *)
