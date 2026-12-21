(* The domain types: ids, the JSON types generated from [api.atd], and the
   inputs that never leave the process. *)

include Ids
include Api_t

(* An enum's name in JSON and in the database: the one in [api.atd]. *)
let enum_name write x =
  match Yojson.Safe.from_string (write x) with
  | `String s -> s
  | _ -> invalid_arg "enum_name: an enum must be written as a JSON string"

let enum_of_name read name =
  match read (Yojson.Safe.to_string (`String name)) with
  | x -> Some x
  | exception (Atdgen_runtime.Oj_run.Error _ | Yojson.Json_error _) -> None

module Side = struct
  type t = side

  let all : t list = [ `Old; `New ]
  let to_string = enum_name (fun x -> Api_j.string_of_side x)
  let of_string = enum_of_name (fun s -> Api_j.side_of_string s)
  let pp ppf x = Format.pp_print_string ppf (to_string x)
end

module Review_state = struct
  type t = review_state

  let all : t list = [ `Open; `Approved; `Closed ]
  let to_string = enum_name (fun x -> Api_j.string_of_review_state x)
  let of_string = enum_of_name (fun s -> Api_j.review_state_of_string s)
  let pp ppf x = Format.pp_print_string ppf (to_string x)
end

module Thread_state = struct
  type t = thread_state

  let all : t list = [ `Open; `Addressed; `Resolved ]
  let to_string = enum_name (fun x -> Api_j.string_of_thread_state x)
  let of_string = enum_of_name (fun s -> Api_j.thread_state_of_string s)
  let pp ppf x = Format.pp_print_string ppf (to_string x)
end

module Verdict = struct
  type t = verdict

  let all : t list = [ `Comment; `Approve; `Request_changes ]
  let to_string = enum_name (fun x -> Api_j.string_of_verdict x)
  let of_string = enum_of_name (fun s -> Api_j.verdict_of_string s)
  let pp ppf x = Format.pp_print_string ppf (to_string x)
end

module Author_kind = struct
  type t = author_kind

  let to_string = enum_name (fun x -> Api_j.string_of_author_kind x)
  let of_string = enum_of_name (fun s -> Api_j.author_kind_of_string s)
  let pp ppf x = Format.pp_print_string ppf (to_string x)
end

module Anchor = struct
  type t = anchor

  let to_string = enum_name (fun x -> Api_j.string_of_anchor x)
  let of_string = enum_of_name (fun s -> Api_j.anchor_of_string s)
  let pp ppf x = Format.pp_print_string ppf (to_string x)
end

(* Lines [first] to [last], 1-based and inclusive. *)
module Line_range = struct
  type t = { first : int; last : int }

  let pp ppf r = Format.fprintf ppf "%d-%d" r.first r.last
end

(* What [Core.comment] needs to start a thread. *)
module New_thread = struct
  type t = {
    path : string;
    side : Side.t;
    lines : Line_range.t;
    body : string;
    suggestion : string option;
  }
end

(* Who an operation acts as. *)
module Identity = struct
  type name =
    | Named of Author.t
    | Git_user  (** [user.name] from the repository's git config. *)

  type t = { name : name; kind : Author_kind.t }
end
