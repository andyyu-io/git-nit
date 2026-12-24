(* What kind of file a response holds. *)
type media = Json | Html | Javascript | Css | Svg | Wasm | Text | Binary

let media_type = function
  | Json -> "application/json"
  | Html -> "text/html; charset=utf-8"
  | Javascript -> "text/javascript; charset=utf-8"
  | Css -> "text/css; charset=utf-8"
  | Svg -> "image/svg+xml"
  | Wasm -> "application/wasm"
  | Text -> "text/plain; charset=utf-8"
  | Binary -> "application/octet-stream"

(* How long a browser may keep a response. *)
type caching =
  | No_store
  | Immutable  (** For what never changes under its URL. *)

let cache_control = function
  | No_store -> "no-store"
  | Immutable -> "public, max-age=31536000, immutable"

type body =
  | Whole of string
  | Streamed of ((Eio.Flow.source_ty Eio.Resource.t -> unit) -> unit)

type t = {
  status : Http.Status.t;
  media : media;
  caching : caching;
  body : body;
}

let json status body =
  { status; media = Json; caching = No_store; body = Whole body }
