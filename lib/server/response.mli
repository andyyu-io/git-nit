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
  | Streamed of ((Cstruct.t -> unit) -> unit)
      (** Given what sends a part of it, sends them all as they come. A part is
          on its way to the browser once that returns. *)

type t = {
  status : Http.Status.t;
  media : media;
  caching : caching;
  body : body;
}

val json : Http.Status.t -> string -> t
(** JSON that a browser doesn't keep. *)
