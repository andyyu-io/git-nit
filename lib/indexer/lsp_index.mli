(** Builds a repository's code index by asking a language server. *)

type language = {
  extension : string;  (** Without its dot, such as [ml]. *)
  id : string;  (** What the protocol calls the language. *)
}

type server = { command : string list; languages : language list }

type progress = {
  indexed : int;  (** How many files are done. *)
  total : int;  (** How many files there are to index. *)
}

val ocaml : server
(** The project's own [ocamllsp], which reads what its compiler wrote, so the
    project must be built. *)

val index :
  Git.proc ->
  clock:float Eio.Time.clock_ty Eio.Resource.t ->
  fs:Fs.t ->
  Git.repo ->
  server ->
  jobs:int ->
  on_progress:(progress -> unit) ->
  Code_index.t
(** Index the files git tracks, as they are in the working tree, with [jobs]
    servers at once. [on_progress] is called before the first file and after
    each one. Names from libraries are left out. An interface's declaration is
    found from a use in another file, so one that has none is left out too. *)
