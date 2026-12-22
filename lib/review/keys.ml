open Model
open Types

let char c : key =
  { name = `Char c; ctrl = false; alt = false; shift = false; meta = false }

let default : Key_action.t -> key = function
  | `Next_file -> char "j"
  | `Previous_file -> char "k"
  | `Next_hunk -> char "n"
  | `Previous_hunk -> char "p"
  | `Toggle_file -> char "x"
  | `Toggle_viewed -> char "v"
  | `Filter_files -> char "t"
  | `Conversation_tab -> char "1"
  | `Commits_tab -> char "2"
  | `Files_tab -> char "3"
  | `Help -> char "?"

type modifier = Ctrl | Alt | Shift | Meta

let modifier_of_string s =
  match String.lowercase_ascii s with
  | "ctrl" -> Some Ctrl
  | "alt" -> Some Alt
  | "shift" -> Some Shift
  | "meta" -> Some Meta
  | _ -> None

(* The modifiers written so far. *)
type held = { ctrl : bool; alt : bool; shift : bool; meta : bool }

let nothing_held = { ctrl = false; alt = false; shift = false; meta = false }

let hold held = function
  | Ctrl -> { held with ctrl = true }
  | Alt -> { held with alt = true }
  | Shift -> { held with shift = true }
  | Meta -> { held with meta = true }

let is_one_character s =
  String.length s > 0
  &&
  let d = String.get_utf_8_uchar s 0 in
  Uchar.utf_decode_is_valid d && Uchar.utf_decode_length d = String.length s

(* The key named by what follows the modifiers. *)
let name_of s : (key_name, Error.key_problem) result =
  match Named_key.of_string (String.lowercase_ascii s) with
  | Some n -> Ok (`Named n)
  | None when String.equal s " " -> Ok (`Named `Space)
  | None when String.equal s "" -> Error No_key
  | None when is_one_character s -> Ok (`Char s)
  | None -> Error (Unknown_key s)

let with_name held s : (key, Error.key_problem) result =
  let { ctrl; alt; shift; meta } = held in
  match name_of s with
  | Ok (`Char c) when shift -> Error (Shift_with_character c)
  | Ok name -> Ok { name; ctrl; alt; shift; meta }
  | Error p -> Error p

(* A [+] with something on each side ends a modifier; a lone [+] or one at the
   end is the key. *)
let rec parse_held held s =
  match String.index_opt s '+' with
  | Some i when i > 0 && i < String.length s - 1 -> (
      let m = String.sub s 0 i in
      let rest = String.sub s (i + 1) (String.length s - i - 1) in
      match modifier_of_string m with
      | Some m -> parse_held (hold held m) rest
      | None -> Error (Error.Unknown_modifier m))
  | Some _ | None -> with_name held s

let parse = function
  | None -> Error Error.No_key
  | Some s -> parse_held nothing_held s

let setting_action (e : Git.config_entry) =
  match Key_action.of_string e.name with
  | Some a -> a
  | None -> Error.fail (Unknown_key_action e.name)

let setting_key action (e : Git.config_entry) =
  match parse e.value with
  | Ok k -> k
  | Error p -> Error.fail (Invalid_key (action, p))

let rec require_distinct = function
  | [] -> ()
  | (b : key_binding) :: rest ->
      (match
         List.find_opt (fun (o : key_binding) -> Key.equal b.key o.key) rest
       with
      | Some o -> Error.fail (Key_bound_twice (b.key, b.action, o.action))
      | None -> ());
      require_distinct rest

let keymap settings =
  let set =
    List.rev_map
      (fun e ->
        let action = setting_action e in
        (action, setting_key action e))
      settings
  in
  let key_of action =
    match List.find_opt (fun (a, _) -> Key_action.equal a action) set with
    | Some (_, k) -> k
    | None -> default action
  in
  let bindings =
    List.map (fun action -> { action; key = key_of action }) Key_action.all
  in
  require_distinct bindings;
  { bindings }
