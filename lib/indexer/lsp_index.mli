(** Builds a repository's code index by asking a language server. *)

type language = {
  extension : string;  (** With its dot, such as [.ml]. *)
  id : string;  (** What the protocol calls the language. *)
}

type server = { command : string list; languages : language list }

val ocaml : server
(** The project's own [ocamllsp], which reads what its compiler wrote, so the
    project must be built. *)

val index :
  Git.proc ->
  clock:float Eio.Time.clock_ty Eio.Resource.t ->
  Git.repo ->
  server ->
  jobs:int ->
  Code_index.t
(** Index the files git tracks, as they are in the working tree, with [jobs]
    servers at once. Names from libraries are left out. An interface's
    declaration is found from a use in another file, so one that has none is
    left out too. *)
