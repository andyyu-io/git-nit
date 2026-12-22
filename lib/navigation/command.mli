(** A shell command run in a process group of its own, so that it can be stopped
    with everything it started. *)

(** Where what a command prints goes. *)
type output =
  | Stderr  (** This process's. *)
  | File of string  (** This path, in place of what it has. *)

val run :
  Eio_unix.Stdenv.base ->
  cwd:string ->
  env:string array ->
  output:output ->
  string ->
  Eio.Process.exit_status
(** Run a command with nothing on its stdin. If the caller is cancelled, its
    processes get SIGTERM, then SIGKILL if any are left after 2 s. A process it
    leaves behind when it ends by itself is let be. *)
