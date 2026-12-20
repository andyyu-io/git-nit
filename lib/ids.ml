(* Identifiers and scalars with their own types. [api.atd] wraps them, so the
   JSON holds plain numbers and strings. *)

module type ID = sig
  type t

  val of_int : int -> t
  val to_int : t -> int
  val equal : t -> t -> bool
  val compare : t -> t -> int
  val to_string : t -> string
  val wrap : int -> t
  val unwrap : t -> int
end

module Id () : ID = struct
  type t = int

  let of_int n = n
  let to_int n = n
  let equal = Int.equal
  let compare = Int.compare
  let to_string = string_of_int
  let wrap n = n
  let unwrap n = n
end

module Review_id = Id ()
module Thread_no = Id ()
module Revision_no = Id ()
module Batch_no = Id ()
module Comment_id = Id ()
module Event_seq = Id ()

(* A git object id. *)
module Oid : sig
  type t

  val of_string : string -> t
  val to_string : t -> string
  val equal : t -> t -> bool
  val short : t -> string
  val wrap : string -> t
  val unwrap : t -> string
end = struct
  type t = string

  let of_string s = s
  let to_string s = s
  let equal = String.equal
  let short s = if String.length s > 12 then String.sub s 0 12 else s
  let wrap s = s
  let unwrap s = s
end

(* A person or agent, by name. Whoever opened a review is its author; anyone
   else acting on it is a reviewer. *)
module Author : sig
  type t

  val of_string : string -> t
  val to_string : t -> string
  val equal : t -> t -> bool
  val wrap : string -> t
  val unwrap : t -> string
end = struct
  type t = string

  let of_string s = s
  let to_string s = s
  let equal = String.equal
  let wrap s = s
  let unwrap s = s
end

(* A moment, written as RFC 3339 in UTC. *)
module Time : sig
  type t

  val now : unit -> t
  val to_string : t -> string
  val of_string : string -> t
  val wrap : string -> t
  val unwrap : t -> string
end = struct
  type t = Ptime.t

  let now () = Ptime_clock.now ()
  let to_string t = Ptime.to_rfc3339 ~frac_s:6 ~tz_offset_s:0 t

  let of_string s =
    match Ptime.of_rfc3339 s with
    | Ok (t, _, _) -> t
    | Error _ -> Printf.ksprintf invalid_arg "not an RFC 3339 timestamp: %s" s

  let wrap = of_string
  let unwrap = to_string
end
