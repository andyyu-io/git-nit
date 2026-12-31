open Model
open Types

let theme file =
  match (Theme_files.read file, Path.(file_prefix (of_string file))) with
  | Some text, Some name ->
      (Theme_name.of_string name, Api_j.theme_of_string text)
  | None, _ | _, None -> Format.kasprintf failwith "no theme in %s" file

let all = Theme_files.file_list |> List.sort String.compare |> List.map theme
