(* Identifiers and scalars with their own types. [api.atd] wraps them, so the
   JSON holds plain numbers and strings. *)

module type ID = sig
  type t

  val of_int : int -> t
  val to_int : t -> int
  val equal : t -> t -> bool
  val hash : t -> int
  val compare : t -> t -> int
  val to_string : t -> string
  val pp : Format.formatter -> t -> unit
  val wrap : int -> t
  val unwrap : t -> int
end

module Id () : ID = struct
  type t = int

  let of_int n = n
  let to_int n = n
  let equal = Int.equal
  let hash = Int.hash
  let compare = Int.compare
  let to_string = string_of_int
  let pp = Format.pp_print_int
  let wrap n = n
  let unwrap n = n
end

(* A line of a file, or a column of a line. People count them from 1, and so does
   git-nit; arrays, strings, SCIP and the language server protocol count from 0.
   An [int] doesn't say which it is, so each way in or out does. *)
module type ORDINAL = sig
  type t

  val of_one_based : int -> t option
  (** [None] below 1. *)

  val of_zero_based : int -> t option
  (** [None] below 0. *)

  val to_one_based : t -> int

  val to_index : t -> int
  (** From 0, for an array or a string. *)

  val shift : t -> int -> t
  (** The one so many after it, or before it if negative. Raises
      [Invalid_argument] before the first. *)

  val equal : t -> t -> bool
  val compare : t -> t -> int

  val pp : Format.formatter -> t -> unit
  (** From 1. *)

  val wrap : int -> t
  (** From 1, as the JSON has it. Raises [Atdgen_runtime.Oj_run.Error] below 1.
  *)

  val unwrap : t -> int
end

module Ordinal (Name : sig
  val plural : string
end) : ORDINAL = struct
  type t = int

  let of_one_based n = if n >= 1 then Some n else None
  let of_zero_based n = if n >= 0 then Some (n + 1) else None
  let to_one_based n = n
  let to_index n = n - 1

  let shift n by =
    match of_one_based (n + by) with
    | Some shifted -> shifted
    | None -> Format.kasprintf invalid_arg "%s count from 1" Name.plural

  let equal = Int.equal
  let compare = Int.compare
  let pp = Format.pp_print_int

  let wrap n =
    match of_one_based n with
    | Some n -> n
    | None ->
        raise
          (Atdgen_runtime.Oj_run.Error
             (Format.asprintf "%s count from 1, not %d" Name.plural n))

  let unwrap n = n
end

module Line = Ordinal (struct
  let plural = "lines"
end)

module Col = Ordinal (struct
  let plural = "columns"
end)

module Review_id = Id ()
module Thread_no = Id ()
module Patchset_no = Id ()
module Batch_no = Id ()
module Comment_id = Id ()
module Event_seq = Id ()
module Draft_entry_id = Id ()
module Symbol_id = Id ()

(* Whether a string is a full git object id: 40 hex digits for SHA-1, 64 for
   SHA-256, in lower case as git prints them. *)
let is_full_hex s =
  (String.length s = 40 || String.length s = 64)
  && String.for_all (function '0' .. '9' | 'a' .. 'f' -> true | _ -> false) s

(* A git commit id. *)
module Oid : sig
  type t

  val of_string : string -> t

  val of_hex : string -> t option
  (** A full object id from a caller, or [None] if it isn't one. *)

  val to_string : t -> string
  val equal : t -> t -> bool
  val hash : t -> int
  val compare : t -> t -> int
  val short : t -> string
  val pp : Format.formatter -> t -> unit

  val pp_short : Format.formatter -> t -> unit
  (** The first 12 characters, as in messages. *)

  val wrap : string -> t
  val unwrap : t -> string
end = struct
  type t = string

  let of_string s = s
  let of_hex s = if is_full_hex s then Some s else None
  let to_string s = s
  let equal = String.equal
  let hash = String.hash
  let compare = String.compare
  let short s = if String.length s > 12 then String.sub s 0 12 else s
  let pp = Format.pp_print_string
  let pp_short ppf s = Format.pp_print_string ppf (short s)
  let wrap s = s
  let unwrap s = s
end

(* A git blob id: a file's contents. *)
module Blob_id : sig
  type t

  val of_string : string -> t

  val of_hex : string -> t option
  (** A full object id from a caller, or [None] if it isn't one. *)

  val to_string : t -> string
  val equal : t -> t -> bool
  val pp : Format.formatter -> t -> unit
  val wrap : string -> t
  val unwrap : t -> string
end = struct
  type t = string

  let of_string s = s
  let of_hex s = if is_full_hex s then Some s else None
  let to_string s = s
  let equal = String.equal
  let pp = Format.pp_print_string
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
  val pp : Format.formatter -> t -> unit
  val wrap : string -> t
  val unwrap : t -> string
end = struct
  type t = string

  let of_string s = s
  let to_string s = s
  let equal = String.equal
  let pp = Format.pp_print_string
  let wrap s = s
  let unwrap s = s
end

(* A moment, written as RFC 3339 in UTC. *)
module Time : sig
  type t

  val now : unit -> t
  val compare : t -> t -> int
  val to_string : t -> string
  val of_string : string -> t
  val pp : Format.formatter -> t -> unit

  val pp_minute : Format.formatter -> t -> unit
  (** To the minute, as people read it: [2026-01-31 09:05 UTC]. *)

  val wrap : string -> t
  val unwrap : t -> string
end = struct
  type t = Ptime.t

  let now () = Ptime_clock.now ()
  let compare = Ptime.compare
  let to_string t = Ptime.to_rfc3339 ~frac_s:6 ~tz_offset_s:0 t

  let of_string s =
    match Ptime.of_rfc3339 s with
    | Ok (t, _, _) -> t
    | Error _ -> Format.kasprintf invalid_arg "not an RFC 3339 timestamp: %s" s

  let pp ppf t = Format.pp_print_string ppf (to_string t)

  let pp_minute ppf t =
    let (year, month, day), ((hour, minute, _), _) = Ptime.to_date_time t in
    Format.fprintf ppf "%04d-%02d-%02d %02d:%02d UTC" year month day hour minute

  let wrap = of_string
  let unwrap = to_string
end

(* The name a person gives a theme of their own in git config. *)
module Theme_name : sig
  type t

  val of_string : string -> t
  val to_string : t -> string
  val equal : t -> t -> bool
  val compare : t -> t -> int
  val pp : Format.formatter -> t -> unit
end = struct
  type t = string

  let of_string s = s
  let to_string s = s
  let equal = String.equal
  let compare = String.compare
  let pp = Format.pp_print_string
end

(* A colour in hex: [#rgb], [#rrggbb] or [#rrggbbaa]. *)
module Colour : sig
  type t

  val of_string : string -> t option
  (** [None] if it isn't written so. *)

  val to_string : t -> string

  val wrap : string -> t
  (** Raises [Atdgen_runtime.Oj_run.Error] if it isn't written so. *)

  val unwrap : t -> string
end = struct
  type t = string

  let is_hex_digit = function
    | '0' .. '9' | 'a' .. 'f' | 'A' .. 'F' -> true
    | _ -> false

  let of_string s =
    match String.strip_prefix ~prefix:"#" s with
    | Some digits
      when List.mem (String.length digits) [ 3; 6; 8 ]
           && String.for_all is_hex_digit digits ->
        Some s
    | Some _ | None -> None

  let to_string s = s

  let wrap s =
    match of_string s with
    | Some colour -> colour
    | None ->
        raise
          (Atdgen_runtime.Oj_run.Error
             (Format.asprintf "%s isn't a colour in hex" s))

  let unwrap s = s
end
