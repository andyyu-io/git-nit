type t = string

let here = "."
let is_absolute = String.starts_with ~prefix:"/"

let components path =
  String.split_on_char '/' path
  |> List.filter (function "" | "." -> false | _ -> true)

let of_components ~absolute components =
  match (absolute, String.concat "/" components) with
  | true, names -> Format.asprintf "/%s" names
  | false, "" -> here
  | false, names -> names

let of_string text =
  of_components ~absolute:(is_absolute text) (components text)

let to_string path = path
let pp = Format.pp_print_string
let equal = String.equal
let hash = String.hash
let compare = String.compare

let join directory path =
  if is_absolute path then path
  else
    of_components ~absolute:(is_absolute directory)
      (components directory @ components path)

let ( / ) directory text = join directory (of_string text)

let parent path =
  match List.rev (components path) with
  | [] -> None
  | _ :: above ->
      Some (of_components ~absolute:(is_absolute path) (List.rev above))

let file_name path =
  match List.last_opt (components path) with
  | None | Some ".." -> None
  | Some name -> Some name

let file_prefix path =
  file_name path
  |> Option.map @@ fun name ->
     let rec start i =
       if i < String.length name && name.[i] = '.' then start (i + 1) else i
     in
     match String.index_from_opt name (start 0) '.' with
     | Some dot -> String.sub name 0 dot
     | None -> name

let extension path =
  Option.bind (file_name path) @@ fun name ->
  match String.rindex_opt name '.' with
  | None | Some 0 -> None
  | Some dot -> Some (String.sub name (dot + 1) (String.length name - dot - 1))

let strip_prefix ~prefix path =
  let rec strip prefix path =
    match (prefix, path) with
    | [], rest -> Some (of_components ~absolute:false rest)
    | outer :: prefix, inner :: path when String.equal outer inner ->
        strip prefix path
    | _ :: _, _ -> None
  in
  if Bool.equal (is_absolute prefix) (is_absolute path) then
    strip (components prefix) (components path)
  else None

let starts_with ~prefix path = Option.is_some (strip_prefix ~prefix path)
let wrap = of_string
let unwrap = to_string
