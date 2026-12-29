open Model
open Types

let colour_setting file (name, value) : colour_setting =
  match (Theme_colour.of_string name, value) with
  | Some name, `String colour -> { name; colour = Colour.wrap colour }
  | _ -> Format.kasprintf failwith "%s: %s isn't a colour" file name

let require_every_colour file colours =
  Theme_colour.all
  |> List.iter @@ fun colour ->
     match
       colours
       |> List.filter @@ fun (c : colour_setting) ->
          Theme_colour.equal c.name colour
     with
     | [ _ ] -> ()
     | [] | _ :: _ :: _ ->
         Format.kasprintf failwith "%s doesn't set %a once" file Theme_colour.pp
           colour

let theme_of_json file text : theme =
  match Yojson.Safe.from_string text with
  | `Assoc [ ("appearance", `String appearance); ("colours", `Assoc colours) ]
    -> (
      let colours = List.map (colour_setting file) colours in
      require_every_colour file colours;
      match Appearance.of_string appearance with
      | Some appearance -> { appearance; colours }
      | None -> Format.kasprintf failwith "%s: no such appearance" file)
  | _ -> Format.kasprintf failwith "%s isn't a theme" file

let theme file =
  match (Theme_files.read file, Path.(file_prefix (of_string file))) with
  | Some text, Some name -> (Theme_name.of_string name, theme_of_json file text)
  | None, _ | _, None -> Format.kasprintf failwith "no theme in %s" file

let all = Theme_files.file_list |> List.sort String.compare |> List.map theme
