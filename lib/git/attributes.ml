type t = { generated : bool; language : string option }

type value =
  | Unspecified  (** No line gives the attribute. *)
  | Unset  (** [-name] *)
  | Set  (** [name] alone. *)
  | Value of string  (** [name=value] *)

let value_of_string = function
  | "unspecified" -> Unspecified
  | "unset" -> Unset
  | "set" -> Set
  | value -> Value value

let generated_name = "linguist-generated"
let language_name = "linguist-language"
let names = [ generated_name; language_name ]

let command commit =
  [
    "check-attr";
    Format.asprintf "--source=%a" Model.Types.Oid.pp commit;
    "--stdin";
    "-z";
  ]
  @ names

(* As GitHub reads it: any value but [false] is true. *)
let is_true = function
  | Unspecified | Unset | Value "false" -> false
  | Set | Value _ -> true

let text = function
  | Unspecified | Unset | Set -> None
  | Value value -> Some value

let parse out =
  let values = Hashtbl.create 64 in
  let rec read = function
    | path :: name :: value :: rest ->
        Hashtbl.replace values (path, name) (value_of_string value);
        read rest
    | [] | [ "" ] -> ()
    | fields ->
        Format.kasprintf failwith "git check-attr gave %S"
          (String.concat "\x00" fields)
  in
  String.split_on_char '\000' out |> read;
  fun path ->
    let value name =
      match Hashtbl.find_opt values (Path.to_string path, name) with
      | Some value -> value
      | None ->
          Format.kasprintf failwith "git check-attr gave no %s for %a" name
            Path.pp path
    in
    {
      generated = is_true (value generated_name);
      language = text (value language_name);
    }
