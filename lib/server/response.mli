(** What the server answers a request with. *)

(** What kind of file a response holds. *)
type media = Json | Html | Javascript | Css | Svg | Wasm | Text | Binary

val media_type : media -> string
(** Its [Content-Type]. *)

(** How long a browser may keep a response. *)
type caching =
  | No_store
  | Immutable  (** For what never changes under its URL. *)

val cache_control : caching -> string
(** Its [Cache-Control]. *)

type body =
  | Whole of string
  | Streamed of ((Eio.Flow.source_ty Eio.Resource.t -> unit) -> unit)
      (** Sent as it is read, by the function this calls with it. *)

type t = {
  status : Http.Status.t;
  media : media;
  caching : caching;
  body : body;
}

val json : Http.Status.t -> string -> t
(** JSON that a browser doesn't keep. *)
