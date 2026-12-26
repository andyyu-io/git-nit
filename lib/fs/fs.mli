(** The filesystem, by {!Path}, through Eio: nothing here blocks other fibers. A
    relative path is from the working directory. A failure raises [Eio.Io],
    unless it says otherwise. *)

type t = Eio.Fs.dir_ty Eio.Path.t
(** The whole filesystem, as [Eio.Stdenv.fs] gives it. *)

type byte_source = Eio.Flow.source_ty Eio.Resource.t
(** Something to read bytes from, such as an open file. *)

val eio : t -> Path.t -> Eio.Fs.dir_ty Eio.Path.t
(** The path for Eio's own functions, such as a process's [cwd]. *)

val exists : t -> Path.t -> bool
(** Whether something is there, through symlinks. *)

val is_file : t -> Path.t -> bool
val read : t -> Path.t -> string

val with_open_in : t -> Path.t -> (Eio.File.ro_ty Eio.Resource.t -> 'a) -> 'a
(** {!read} as a flow, for a file too large to hold in memory. *)

val write : t -> Path.t -> string -> unit
(** Makes the file, or replaces what it holds. *)

val with_open_out : t -> Path.t -> (Eio.File.rw_ty Eio.Resource.t -> 'a) -> 'a
(** {!write} from a flow. *)

val read_dir : t -> Path.t -> Path.t list
(** What a directory holds, from that directory, by name. *)

val with_temp_dir : t -> prefix:string -> (Path.t -> 'a) -> 'a
(** Runs with an empty directory only we can read, then removes it with all it
    holds. *)

val with_lock : Path.t -> (unit -> 'a) -> 'a option
(** Runs holding a lock on a file, made if it isn't there, or gives [None] at
    once if anyone holds it, in this process or another. The system frees the
    lock of a process that dies. *)

val canonicalize : Path.t -> Path.t option
(** The absolute path without symlinks or [..], or [None] if it can't be
    followed, as when nothing is there. *)

val reason : Eio.Exn.err -> string
(** Why an operation failed, for people: [No such file or directory]. *)
