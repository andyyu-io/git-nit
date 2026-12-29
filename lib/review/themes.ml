open Model
open Types

let builtin base : theme = { base; overrides = [] }

let default : themes =
  { light = builtin `Github_light; dark = builtin `Github_dark }

(* A variable of the section [nit.theme.<theme>]. *)
type custom_setting = {
  theme : Theme_name.t;
  variable : Custom_theme.variable;
  value : string option;
}

type setting =
  | Chosen of Appearance.t * string option
      (** The theme for an appearance, by name. *)
  | Custom of custom_setting

let custom_setting theme name value =
  match Custom_theme.variable_of_string name with
  | Some variable -> Custom { theme; variable; value }
  | None -> Error.fail (Unknown_theme_variable (theme, name))

(* A theme's name may have dots in it, but a variable's can't. *)
let setting ({ name; value } : Git.config_entry) =
  match String.rindex_opt name '.' with
  | Some dot ->
      let theme = String.sub name 0 dot |> Theme_name.of_string in
      let variable = String.sub name (dot + 1) (String.length name - dot - 1) in
      custom_setting theme variable value
  | None -> (
      match Appearance.of_string name with
      | Some appearance -> Chosen (appearance, value)
      | None -> Error.fail (Unknown_theme_setting name))

let require_own_name name =
  match Builtin_theme.of_string (Theme_name.to_string name) with
  | Some theme -> Error.fail (Builtin_theme_redefined theme)
  | None -> ()

let base_of name value =
  Option.bind value Builtin_theme.of_string
  |> Error.or_fail (Unknown_theme_base (name, value))

let colour_of theme colour value =
  Option.bind value Colour.of_string
  |> Error.or_fail (Invalid_colour { theme; colour; value })

(* The theme its settings make, the last of each variable first. *)
let custom name settings : theme =
  require_own_name name;
  let base =
    settings
    |> List.find_map (fun s ->
        match s.variable with
        | Base -> Some (base_of name s.value)
        | Colour _ -> None)
    |> Error.or_fail (No_theme_base name)
  in
  let override colour : colour_override option =
    settings
    |> List.find_map @@ fun s ->
       match s.variable with
       | Colour set when Theme_colour.equal set colour ->
           Some { name = colour; colour = colour_of name colour s.value }
       | Colour _ | Base -> None
  in
  { base; overrides = List.filter_map override Theme_colour.all }

(* The user's own themes, by name. *)
let customs settings =
  let settings =
    settings
    |> List.filter_map (function Custom s -> Some s | Chosen _ -> None)
    |> List.rev
  in
  settings
  |> List.map (fun s -> s.theme)
  |> List.sort_uniq Theme_name.compare
  |> List.map @@ fun name ->
     let own = List.filter (fun s -> Theme_name.equal s.theme name) settings in
     (name, custom name own)

let find customs name =
  match Builtin_theme.of_string name with
  | Some theme -> Some (builtin theme)
  | None ->
      customs
      |> List.find_map @@ fun (custom, theme) ->
         if Theme_name.equal custom (Theme_name.of_string name) then Some theme
         else None

let choose customs (themes : themes) appearance value : themes =
  let theme =
    Option.bind value (find customs)
    |> Error.or_fail
         (Unknown_theme
            {
              appearance;
              value;
              custom = List.map (fun (name, _) -> name) customs;
            })
  in
  match appearance with
  | Appearance.Light -> { themes with light = theme }
  | Appearance.Dark -> { themes with dark = theme }

let themes entries =
  let settings = List.map setting entries in
  let customs = customs settings in
  settings
  |> List.fold ~init:default @@ fun themes -> function
     | Chosen (appearance, value) -> choose customs themes appearance value
     | Custom _ -> themes
