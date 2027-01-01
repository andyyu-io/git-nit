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

  let all : t list = [ `Open; `Merged; `Cancelled ]
  let to_string = enum_name (fun x -> Api_j.string_of_review_state_kind x)
  let of_string = enum_of_name (fun s -> Api_j.review_state_kind_of_string s)
  let pp ppf x = Format.pp_print_string ppf (to_string x)
end

module Review_outcome = struct
  type t = review_outcome

  let all : t list = [ `Merged; `Cancelled ]
  let to_string = enum_name (fun x -> Api_j.string_of_review_outcome x)
  let of_string = enum_of_name (fun s -> Api_j.review_outcome_of_string s)
  let pp ppf x = Format.pp_print_string ppf (to_string x)
end

module Review_state = struct
  type t = review_state

  let kind : t -> Review_state_kind.t = function
    | `Open -> `Open
    | `Closed { outcome; by = _; at = _ } -> (outcome :> Review_state_kind.t)

  (* How it ended, by whom and when, if it is closed. *)
  let closure : t -> closure option = function
    | `Closed c -> Some c
    | `Open -> None

  let pp ppf x = Review_state_kind.pp ppf (kind x)
end

(* How a list of reviews is ordered. *)
module Review_order = struct
  type t = { sort : Review_sort.t; direction : Direction.t }

  let default = { sort = Created; direction = Desc }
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

  let all : t list = [ `Approve; `Request_changes ]
  let to_string = enum_name (fun x -> Api_j.string_of_verdict x)
  let of_string = enum_of_name (fun s -> Api_j.verdict_of_string s)
  let pp ppf x = Format.pp_print_string ppf (to_string x)
end

(* A review's latest verdict, if it has one: what a list is filtered by. *)
module Latest_verdict = struct
  type t = verdict option

  let all : t list = None :: List.map Option.some Verdict.all
  let to_string = function None -> "none" | Some v -> Verdict.to_string v

  let of_string = function
    | "none" -> Some None
    | s -> Verdict.of_string s |> Option.map Option.some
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

(* The name of a colour of the web UI: a field of [theme_colours], as [api.atd]
   writes it. *)
module Theme_colour : sig
  type t

  val all : t list
  val of_string : string -> t option
  val equal : t -> t -> bool
  val pp : Format.formatter -> t -> unit

  val set : t -> Colour.t -> theme_colours -> theme_colours
  (** The colours with one changed. *)
end = struct
  type t = string

  let fields colours =
    match Yojson.Safe.from_string (Api_j.string_of_theme_colours colours) with
    | `Assoc fields -> fields
    | _ -> invalid_arg "theme_colours isn't a JSON object"

  let every colour : theme_colours =
    {
      text = colour;
      text_muted = colour;
      background = colour;
      background_muted = colour;
      quote_background = colour;
      border = colour;
      border_muted = colour;
      accent = colour;
      accent_text = colour;
      branch_background = colour;
      success = colour;
      primary_button = colour;
      primary_button_text = colour;
      attention = colour;
      done_ = colour;
      danger = colour;
      badge_open = colour;
      badge_merged = colour;
      badge_cancelled = colour;
      badge_text = colour;
      active_tab = colour;
      added_line = colour;
      added_line_number = colour;
      added_word = colour;
      deleted_line = colour;
      deleted_line_number = colour;
      deleted_word = colour;
      hunk_header_background = colour;
      hunk_header_text = colour;
      app_bar_background = colour;
      highlighted_line = colour;
      shadow = colour;
      syntax_keyword = colour;
      syntax_string = colour;
      syntax_comment = colour;
      syntax_function = colour;
      syntax_constant = colour;
      syntax_type = colour;
      syntax_tag = colour;
    }

  let all =
    fields (every (Colour.wrap "#000")) |> List.map (fun (name, _) -> name)

  let equal = String.equal
  let of_string s = List.find_opt (equal s) all
  let pp = Format.pp_print_string

  let set name colour colours =
    let change (field, value) =
      if equal field name then (field, `String (Colour.to_string colour))
      else (field, value)
    in
    `Assoc (fields colours |> List.map change)
    |> Yojson.Safe.to_string |> Api_j.theme_colours_of_string
end

(* What the system is set to, which a theme is chosen for. *)
module Appearance = struct
  type t = appearance

  let all : t list = [ `Light; `Dark ]
  let to_string = enum_name (fun x -> Api_j.string_of_appearance x)
  let of_string = enum_of_name (fun s -> Api_j.appearance_of_string s)
  let pp ppf x = Format.pp_print_string ppf (to_string x)

  (* The git config section whose variables choose the themes. *)
  let section = "nit.theme"

  (* The git config variable that chooses the appearance's theme. *)
  let pp_setting ppf x = Format.fprintf ppf "%s.%a" section pp x
end

(* A theme of the user's own, which git config's section [nit.theme.<name>]
   makes. *)
module Custom_theme = struct
  type variable = Base | Colour of Theme_colour.t

  let variables =
    Base :: List.map (fun colour -> Colour colour) Theme_colour.all

  let pp_variable ppf = function
    | Base -> Format.pp_print_string ppf "base"
    | Colour colour -> Theme_colour.pp ppf colour

  let variable_of_string = function
    | "base" -> Some Base
    | s -> Theme_colour.of_string s |> Option.map (fun colour -> Colour colour)

  let pp_section ppf name =
    Format.fprintf ppf "%s.%a" Appearance.section Theme_name.pp name

  (* The git config variable that sets the theme's base or one of its colours. *)
  let pp_setting name ppf variable =
    Format.fprintf ppf "%a.%a" pp_section name pp_variable variable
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

(* The command that builds a project's code index. One set in a file the project
   commits runs only where someone has approved it. *)
module Index_command = struct
  type t = string

  let path = Path.of_string ".git-nit"
  let setting = "index.command"

  (* The git config variable that sets it for a project without the file. *)
  let config_setting = "nit.index-command"

  (* The environment variable that tells the command where to write its SCIP
     files. *)
  let out_dir_variable = "SCIP_OUTDIR"

  let replace_char c replacement s =
    String.split_on_char c s |> String.concat replacement

  (* The git config variable that says whether a command is approved, [y] or
     [n]. Git refuses a line break in a variable's name, so one is written [\n],
     and a backslash [\\] to tell them apart. *)
  let approved_setting (command : t) =
    command |> replace_char '\\' {|\\|} |> replace_char '\n' {|\n|}
    |> Format.asprintf "nit.index-command.%s.approved"

  let pp ppf (command : t) = Format.pp_print_string ppf command
end

(* What an occurrence of a symbol in code does. *)
module Symbol_role = struct
  type t =
    | Definition
    | Declaration  (** Without its definition, as in an [.mli]. *)
    | Reference

  (* How the code indexes store it: short, as each occurrence has one. *)
  let to_code = function
    | Definition -> "d"
    | Declaration -> "c"
    | Reference -> "r"

  let of_code = function
    | "d" -> Some Definition
    | "c" -> Some Declaration
    | "r" -> Some Reference
    | _ -> None
end

(* How an indexer says one symbol relates to another. *)
module Symbol_relation = struct
  type t =
    | Implements  (** Such as a class's method to its interface's. *)
    | Referenced_with  (** References to either are references to the other. *)
    | Defined_by  (** The other's definition is this one's. *)
    | Has_type  (** The other's definition is this one's type's. *)

  let to_string = function
    | Implements -> "implements"
    | Referenced_with -> "referenced_with"
    | Defined_by -> "defined_by"
    | Has_type -> "has_type"

  let of_string = function
    | "implements" -> Some Implements
    | "referenced_with" -> Some Referenced_with
    | "defined_by" -> Some Defined_by
    | "has_type" -> Some Has_type
    | _ -> None
end

(* What to find about the symbol at a position. *)
module Symbol_query = struct
  type t = Definition | Declaration | References | Implementation

  let all = [ Definition; Declaration; References; Implementation ]

  let to_string = function
    | Definition -> "definition"
    | Declaration -> "declaration"
    | References -> "references"
    | Implementation -> "implementation"

  let of_string s =
    List.find_opt (fun query -> String.equal (to_string query) s) all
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

(* Lines [first] to [last], inclusive. *)
module Line_range = struct
  type t = { first : Line.t; last : Line.t }

  let pp ppf r = Format.fprintf ppf "%a-%a" Line.pp r.first Line.pp r.last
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

module Snapshot = struct
  type t = snapshot

  let find n snapshots =
    match List.find_opt (fun (p : t) -> Snapshot_no.equal p.n n) snapshots with
    | Some snapshot -> snapshot
    | None -> Format.kasprintf failwith "no snapshot %a" Snapshot_no.pp n

  (* The last of a review's snapshots, oldest first: it has at least one. *)
  let latest snapshots : t =
    match List.last_opt snapshots with
    | Some latest -> latest
    | None -> failwith "a review has at least one snapshot"
end

module Batch = struct
  type t = batch

  let find n batches =
    match List.find_opt (fun (b : t) -> Batch_no.equal b.n n) batches with
    | Some batch -> batch
    | None -> Format.kasprintf failwith "no batch %a" Batch_no.pp n
end

module Review_comment = struct
  type t = review_comment

  let find n comments =
    match
      List.find_opt (fun (x : t) -> Review_comment_no.equal x.n n) comments
    with
    | Some comment -> comment
    | None ->
        Format.kasprintf failwith "no review comment %a" Review_comment_no.pp n
end

(* What [Drafts.comment] needs to start a thread. *)
module New_thread = struct
  type t = {
    path : Path.t;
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
