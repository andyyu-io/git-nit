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

module Review_state_kind = struct
  type t = review_state_kind

  let all : t list = [ `Open; `Approved; `Closed ]
  let to_string = enum_name (fun x -> Api_j.string_of_review_state_kind x)
  let of_string = enum_of_name (fun s -> Api_j.review_state_kind_of_string s)
  let pp ppf x = Format.pp_print_string ppf (to_string x)
end

module Review_state = struct
  type t = review_state

  (* The states a review can be put in without closing it. *)
  type live = [ `Open | `Approved ]

  let kind : t -> Review_state_kind.t = function
    | `Open -> `Open
    | `Approved -> `Approved
    | `Closed _ -> `Closed

  (* Who closed it and when, if it is closed. *)
  let closure : t -> closure option = function
    | `Closed c -> Some c
    | `Open | `Approved -> None

  let pp ppf x = Review_state_kind.pp ppf (kind x)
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

(* Something the web UI does from the keyboard. *)
module Key_action = struct
  type t = key_action

  let all : t list =
    [
      `Next_file;
      `Previous_file;
      `Next_hunk;
      `Previous_hunk;
      `Toggle_file;
      `Toggle_viewed;
      `Filter_files;
      `Conversation_tab;
      `Commits_tab;
      `Files_tab;
      `Help;
    ]

  let to_string = enum_name (fun x -> Api_j.string_of_key_action x)
  let of_string = enum_of_name (fun s -> Api_j.key_action_of_string s)
  let equal (a : t) (b : t) = a = b
  let pp ppf x = Format.pp_print_string ppf (to_string x)

  (* The git config section whose variables bind keys to actions. *)
  let section = "nit.keys"

  (* The git config variable that binds the action's key. *)
  let pp_setting ppf x = Format.fprintf ppf "%s.%a" section pp x
end

(* The colours the web UI is drawn in. *)
module Theme = struct
  type t = theme

  let all : t list =
    [ `Github_light; `Github_dark; `Solarized_light; `Solarized_dark ]

  let to_string = enum_name (fun x -> Api_j.string_of_theme x)
  let of_string = enum_of_name (fun s -> Api_j.theme_of_string s)
  let pp ppf x = Format.pp_print_string ppf (to_string x)
end

(* What the system is set to, which a theme is chosen for. *)
module Appearance = struct
  type t = Light | Dark

  let all = [ Light; Dark ]
  let to_string = function Light -> "light" | Dark -> "dark"
  let of_string s = List.find_opt (fun x -> String.equal (to_string x) s) all
  let pp ppf x = Format.pp_print_string ppf (to_string x)

  (* The git config section whose variables choose the themes. *)
  let section = "nit.theme"

  (* The git config variable that chooses the appearance's theme. *)
  let pp_setting ppf x = Format.fprintf ppf "%s.%a" section pp x
end

(* A TCP port the web UI is served on. *)
module Port = struct
  type t = int

  (* The git config variable that holds the port `serve` reuses. *)
  let setting = "nit.port"

  let of_string s : t option =
    match int_of_string_opt s with
    | Some n when n >= 1 && n <= 65535 && String.equal (string_of_int n) s ->
        Some n
    | Some _ | None -> None

  let pp = Format.pp_print_int
end

(* The command that writes a project's SCIP indexes, set in a file the project
   commits. One line of text, so what someone is asked to allow is all of what
   runs. *)
module Index_command : sig
  type t

  val file : string
  (** The committed file, in git config's syntax. *)

  val setting : string
  (** The variable that holds the command in {!file}. *)

  val of_string : string -> t option
  (** [None] for a command that is empty or has control characters. *)

  val to_string : t -> string
  val equal : t -> t -> bool
  val pp : Format.formatter -> t -> unit
end = struct
  type t = string

  let file = ".git-nit.config"
  let setting = "index.command"
  let is_control c = Char.code c < 0x20 || Char.code c = 0x7f

  let of_string s =
    if String.equal (String.trim s) "" || String.exists is_control s then None
    else Some s

  let to_string s = s
  let equal = String.equal
  let pp = Format.pp_print_string
end

(* An answer to whether a repository's index command may run. *)
module Index_answer = struct
  type t = Approve | Refuse

  let to_string = function Approve -> "y" | Refuse -> "n"

  let of_string = function
    | "y" -> Some Approve
    | "n" -> Some Refuse
    | _ -> None

  (* The git config variable that holds the answer for a command, whose text is
     the variable's subsection. *)
  let setting command =
    Format.asprintf "nit.index-command.%a.approved" Index_command.pp command
end

module Named_key = struct
  type t = named_key

  let all : t list =
    [
      `Enter;
      `Escape;
      `Tab;
      `Space;
      `Backspace;
      `Delete;
      `Up;
      `Down;
      `Left;
      `Right;
      `Home;
      `End;
      `Page_up;
      `Page_down;
    ]

  let to_string = enum_name (fun x -> Api_j.string_of_named_key x)
  let of_string = enum_of_name (fun s -> Api_j.named_key_of_string s)
  let pp ppf x = Format.pp_print_string ppf (to_string x)
end

(* A key with its modifiers, written as git config takes it: ctrl+k, ?. *)
module Key = struct
  type t = key

  let equal (a : t) (b : t) =
    (match (a.name, b.name) with
      | `Char x, `Char y -> String.equal x y
      | `Named x, `Named y -> x = y
      | `Char _, `Named _ | `Named _, `Char _ -> false)
    && Bool.equal a.ctrl b.ctrl && Bool.equal a.alt b.alt
    && Bool.equal a.shift b.shift && Bool.equal a.meta b.meta

  let pp ppf (k : t) =
    let modifier held name = if held then Format.fprintf ppf "%s+" name in
    modifier k.ctrl "ctrl";
    modifier k.alt "alt";
    modifier k.shift "shift";
    modifier k.meta "meta";
    match k.name with
    | `Char c -> Format.pp_print_string ppf c
    | `Named n -> Named_key.pp ppf n
end

(* Lines [first] to [last], 1-based and inclusive. *)
module Line_range = struct
  type t = { first : int; last : int }

  let pp ppf r = Format.fprintf ppf "%d-%d" r.first r.last
end

(* A hunk of a diff by the lines it covers on each side, as git's [@@] header
   gives them: a side with no lines ([count] 0) starts after line [start]. *)
module Hunk_span = struct
  type t = {
    old_start : int;
    old_count : int;
    new_start : int;
    new_count : int;
  }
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
  type t =
    | Named of author  (** A name given by the caller, acting as either kind. *)
    | Git_user
        (** A person named by [user.name] from the repository's git config. An
            agent can't be: [user.name] is the person's. *)
end
