(** A path in a filesystem or a git repository, absolute or relative, after
    Rust's [std::path]. Nothing here looks at the filesystem: {!Fs} does.

    A path has no empty or [.] components and no trailing slash, so two ways of
    writing one path are equal: [./a//b/] is [a/b]. [..] is kept, since what it
    means depends on symlinks. *)

type t

val here : t
(** The directory a relative path is from, [.]: the working directory, or a
    repository's root for the path of a file in it. *)

val of_string : string -> t
val to_string : t -> string
val pp : Format.formatter -> t -> unit
val equal : t -> t -> bool
val hash : t -> int

val compare : t -> t -> int
(** By bytes, as git sorts paths. *)

val is_absolute : t -> bool

val join : t -> t -> t
(** The second path, taken from the first: the second alone if it's absolute. *)

val ( / ) : t -> string -> t
(** {!join} with a path written out. *)

val parent : t -> t option
(** The directory it is in: {!here} for a relative path of one component, and
    [None] for {!here} and [/]. *)

val file_name : t -> string option
(** The last component, unless there is none or it is [..]. *)

val file_prefix : t -> string option
(** The file name before its first dot, not counting dots that start it: [a] for
    [a.test.ml], and the whole of [.bashrc]. *)

val extension : t -> string option
(** What follows the last dot of the file name, unless that dot starts it: [ml]
    for [a.test.ml]. *)

val strip_prefix : prefix:t -> t -> t option
(** The path from a directory it is in, or {!here} if it is that directory.
    Compares whole components: [ab/c] isn't in [a]. *)

val starts_with : prefix:t -> t -> bool
(** Whether {!strip_prefix} finds it there. *)

(** {1 For atdgen} *)

val wrap : string -> t
val unwrap : t -> string
