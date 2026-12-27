(** A language server process, spoken to over its stdin and stdout. *)

type t

val start :
  sw:Eio.Switch.t ->
  Git.proc ->
  clock:float Eio.Time.clock_ty Eio.Resource.t ->
  command:string list ->
  root:Path.t ->
  t
(** Start a server for the project in [root], and stop it when [sw] ends. Every
    function here raises [Error.Error (Language_server_failed _)] when the
    server stops working. *)

val open_file : t -> path:Path.t -> language:string -> string -> unit
(** Give the server a file's text. Paths are absolute. *)

val close_file : t -> path:Path.t -> unit
(** Close a file, once the server has said what is wrong with it. *)

type diagnostic = { position : Code_index.position; message : string }

val errors : t -> (Path.t * diagnostic) list
(** The errors the server has found in the files closed, in no order. Waits a
    few seconds for those it has said nothing about yet, then leaves them out: a
    server need not say that nothing is wrong. *)

type token = { position : Code_index.position; length : int; kind : string }
(** A piece of a file's text, with its semantic token type. *)

val tokens : t -> path:Path.t -> token list
(** An open file's semantic tokens, in the order the server sends them. *)

type wanted =
  | Definition
  | Declaration  (** Where an interface declares it, such as an [.mli]. *)

type location = { path : Path.t; position : Code_index.position }

val locate :
  t ->
  wanted ->
  path:Path.t ->
  Code_index.position ->
  (location list, Jsonrpc.Response.Error.t) result
(** Where the name at a position is defined or declared. Servers also answer
    with an error for a name that has no answer, such as a definition's own. *)

val hover :
  t ->
  path:Path.t ->
  Code_index.position ->
  (string option, Jsonrpc.Response.Error.t) result
(** What an editor shows for the name at a position, such as its type and
    documentation, in Markdown. *)
