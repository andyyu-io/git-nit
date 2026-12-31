open Model
open Types

let builtin = Builtin_themes.all
let names themes = List.map (fun (name, _) -> name) themes

let find themes value =
  themes
  |> List.find_map @@ fun (name, theme) ->
     if Theme_name.equal name (Theme_name.of_string value) then Some theme
     else None

let default : themes =
  let theme name = find builtin name |> Option.get in
  { light = theme "github-light"; dark = theme "github-dark" }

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
  match find builtin (Theme_name.to_string name) with
  | Some _ -> Error.fail (Builtin_theme_redefined name)
  | None -> ()

let base_of theme value =
  Option.bind value (find builtin)
  |> Error.or_fail (Unknown_theme_base { theme; value; bases = names builtin })

let colour_of theme colour value =
  Option.bind value Colour.of_string
  |> Error.or_fail (Invalid_colour { theme; colour; value })

(* A theme of the user's own. *)
type custom = {
  base : theme option;  (** [None] for the default of what it's used for. *)
  changes : (Theme_colour.t * Colour.t) list;  (** In the order set. *)
}

let default_for : Appearance.t -> theme = function
  | `Light -> default.light
  | `Dark -> default.dark

let theme_of_custom appearance { base; changes } : theme =
  let base = Option.value base ~default:(default_for appearance) in
  let colours =
    changes
    |> List.fold ~init:base.colours @@ fun colours (name, colour) ->
       Theme_colour.set name colour colours
  in
  { base with colours }

(* A theme that can be chosen. *)
type available = Builtin of theme | Custom_theme of custom

let theme_for appearance = function
  | Builtin theme -> theme
  | Custom_theme custom -> theme_of_custom appearance custom

let add_setting custom { theme; variable; value } =
  match variable with
  | Custom_theme.Base -> { custom with base = Some (base_of theme value) }
  | Colour name ->
      let change = (name, colour_of theme name value) in
      { custom with changes = custom.changes @ [ change ] }

let custom name settings =
  require_own_name name;
  settings |> List.fold ~init:{ base = None; changes = [] } add_setting

(* The user's own themes, by name. *)
let customs settings =
  let settings =
    settings
    |> List.filter_map @@ function Custom s -> Some s | Chosen _ -> None
  in
  settings
  |> List.map (fun s -> s.theme)
  |> List.sort_uniq Theme_name.compare
  |> List.map @@ fun name ->
     let own = List.filter (fun s -> Theme_name.equal s.theme name) settings in
     (name, Custom_theme (custom name own))

let choose available (themes : themes) appearance value : themes =
  let theme =
    Option.bind value (find available)
    |> Error.or_fail
         (Unknown_theme { appearance; value; themes = names available })
    |> theme_for appearance
  in
  match appearance with
  | `Light -> { themes with light = theme }
  | `Dark -> { themes with dark = theme }

let themes entries =
  let settings = List.map setting entries in
  let available =
    List.map (fun (name, theme) -> (name, Builtin theme)) builtin
    @ customs settings
  in
  settings
  |> List.fold ~init:default @@ fun themes -> function
     | Chosen (appearance, value) -> choose available themes appearance value
     | Custom _ -> themes
