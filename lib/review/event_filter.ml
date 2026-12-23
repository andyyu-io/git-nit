open Model
open Types

module Kind = struct
  type t =
    | Patchset
    | Comment
    | Addressed
    | Resolved
    | Reopened
    | Note
    | Approved
    | Changes_requested
    | Closed

  let all =
    [
      Patchset;
      Comment;
      Addressed;
      Resolved;
      Reopened;
      Note;
      Approved;
      Changes_requested;
      Closed;
    ]

  let to_string = function
    | Patchset -> "patchset"
    | Comment -> "comment"
    | Addressed -> "addressed"
    | Resolved -> "resolved"
    | Reopened -> "reopened"
    | Note -> "note"
    | Approved -> "approved"
    | Changes_requested -> "changes_requested"
    | Closed -> "closed"

  let of_string s = List.find_opt (fun k -> String.equal (to_string k) s) all
  let pp ppf k = Format.pp_print_string ppf (to_string k)

  let of_event : watch_event -> t = function
    | `Patchset _ -> Patchset
    | `Comment _ -> Comment
    | `Addressed _ -> Addressed
    | `Resolved _ -> Resolved
    | `Reopened _ -> Reopened
    | `Note _ -> Note
    | `Approved _ -> Approved
    | `Changes_requested _ -> Changes_requested
    | `Closed _ -> Closed
end

type 'a test = In of 'a list | Not_in of 'a list
type requirement = Kind of Kind.t test | Author_name of Author.t test
type t = requirement list

type problem =
  | Unknown_key of string
  | Unknown_kind of string
  | No_operator of string
  | No_value of string
  | Unclosed_list of string
  | Empty_requirement
  | Unexpected_character of char * string

let everything = []
let kind_key = "kind"
let author_name_key = "author.name"

(* A patchset has no author: the branch moved, whoever moved it. *)
let author_name : watch_event -> Author.t option = function
  | `Patchset _ -> None
  | `Comment e -> Some e.author.name
  | `Addressed e | `Resolved e | `Reopened e -> Some e.author.name
  | `Note e -> Some e.author.name
  | `Approved e | `Changes_requested e -> Some e.author.name
  | `Closed e -> Some e.author.name

(* As in Kubernetes, an event without the field passes [!=] and [notin]. *)
let meets equal field test =
  let among values =
    Option.fold field ~none:false ~some:(fun v -> List.exists (equal v) values)
  in
  match test with
  | In values -> among values
  | Not_in values -> not (among values)

let passes filter event =
  List.for_all
    (function
      | Kind test -> meets ( = ) (Some (Kind.of_event event)) test
      | Author_name test -> meets Author.equal (author_name event) test)
    filter

(* Parsing *)

let ( let* ) = Result.bind

let rec map_all f = function
  | [] -> Ok []
  | x :: rest ->
      let* y = f x in
      let* ys = map_all f rest in
      Ok (y :: ys)

(* Splits at the commas that aren't in a list's parentheses. *)
let requirements text =
  let rec go start depth i =
    if i = String.length text then [ String.sub text start (i - start) ]
    else
      match text.[i] with
      | ',' when depth = 0 ->
          String.sub text start (i - start) :: go (i + 1) 0 (i + 1)
      | '(' -> go start (depth + 1) (i + 1)
      | ')' -> go start (max 0 (depth - 1)) (i + 1)
      | _ -> go start depth (i + 1)
  in
  List.map String.trim (go 0 0 0)

let is_key_char = function
  | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_' | '-' | '.' -> true
  | _ -> false

let after prefix s =
  if String.starts_with ~prefix s then
    let n = String.length prefix in
    Some (String.trim (String.sub s n (String.length s - n)))
  else None

let split_key text =
  let rec length i =
    if i < String.length text && is_key_char text.[i] then length (i + 1) else i
  in
  let n = length 0 in
  (String.sub text 0 n, String.trim (String.sub text n (String.length text - n)))

let value key text =
  let text = String.trim text in
  let reserved = function '(' | ')' | '=' | '!' | ',' -> true | _ -> false in
  match Seq.find reserved (String.to_seq text) with
  | Some c -> Error (Unexpected_character (c, text))
  | None when text = "" -> Error (No_value key)
  | None -> Ok text

let values key text =
  let* listed = Option.to_result ~none:(No_value key) (after "(" text) in
  if not (String.ends_with ~suffix:")" listed) then Error (Unclosed_list key)
  else
    String.sub listed 0 (String.length listed - 1)
    |> String.split_on_char ','
    |> map_all (value key)

let one key text = Result.map (fun v -> [ v ]) (value key text)
let is_in values = In values
let is_not_in values = Not_in values

(* The operators, each before any that it starts with. *)
let operators =
  [
    ("!=", one, is_not_in);
    ("==", one, is_in);
    ("=", one, is_in);
    ("notin", values, is_not_in);
    ("in", values, is_in);
  ]

let test key ~written rest =
  let operator (symbol, operands, test) =
    Option.map
      (fun rest -> Result.map test (operands key rest))
      (after symbol rest)
  in
  Option.value
    (List.find_map operator operators)
    ~default:(Error (No_operator written))

let map_test f = function
  | In values -> Result.map is_in (map_all f values)
  | Not_in values -> Result.map is_not_in (map_all f values)

let kind name = Option.to_result ~none:(Unknown_kind name) (Kind.of_string name)

let requirement text =
  let key, rest = split_key text in
  let test () = test key ~written:text rest in
  if text = "" then Error Empty_requirement
  else if String.equal key kind_key then
    let* names = test () in
    Result.map (fun kinds -> Kind kinds) (map_test kind names)
  else if String.equal key author_name_key then
    let* names = test () in
    Result.map
      (fun names -> Author_name names)
      (map_test (fun name -> Ok (Author.of_string name)) names)
  else Error (Unknown_key (if key = "" then text else key))

let parse text = map_all requirement (requirements text)

(* Printing *)

let comma ppf () = Format.pp_print_string ppf ", "
let listed pp = Format.pp_print_list ~pp_sep:comma pp

let pp_requirement ppf requirement =
  let test pp ppf = function
    | In values -> Format.fprintf ppf "in (%a)" (listed pp) values
    | Not_in values -> Format.fprintf ppf "notin (%a)" (listed pp) values
  in
  match requirement with
  | Kind kinds -> Format.fprintf ppf "%s %a" kind_key (test Kind.pp) kinds
  | Author_name names ->
      Format.fprintf ppf "%s %a" author_name_key (test Author.pp) names

let pp = listed pp_requirement

let pp_problem ppf = function
  | Unknown_key key ->
      Format.fprintf ppf "%a isn't a key to filter by: use %a" Code.string key
        (listed Code.string)
        [ kind_key; author_name_key ]
  | Unknown_kind name ->
      Format.fprintf ppf "%a isn't a kind of event: use %a" Code.string name
        (listed (Code.pp Kind.pp))
        Kind.all
  | No_operator written ->
      Format.fprintf ppf "%a needs one of %a after its key" Code.string written
        (listed Code.string)
        [ "="; "!="; "in"; "notin" ]
  | No_value key ->
      Format.fprintf ppf
        "%a needs a value, or a list in parentheses after %a or %a" Code.string
        key Code.string "in" Code.string "notin"
  | Unclosed_list key ->
      Format.fprintf ppf "the list for %a doesn't end with %a" Code.string key
        Code.string ")"
  | Empty_requirement ->
      Format.fprintf ppf "a requirement, such as %a, is missing" Code.string
        "kind=comment"
  | Unexpected_character (c, value) ->
      Format.fprintf ppf "%a can't have %a in it" Code.string value Code.string
        (String.make 1 c)
