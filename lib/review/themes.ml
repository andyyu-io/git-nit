open Model
open Types

let default : themes = { light = `Github_light; dark = `Github_dark }

let setting_appearance (e : Git.config_entry) =
  match Appearance.of_string e.name with
  | Some a -> a
  | None -> Error.fail (Unknown_theme_setting e.name)

let setting_theme appearance (e : Git.config_entry) =
  match Option.bind e.value Theme.of_string with
  | Some t -> t
  | None -> Error.fail (Unknown_theme (appearance, e.value))

let set (themes : themes) e : themes =
  let appearance = setting_appearance e in
  let theme = setting_theme appearance e in
  match appearance with
  | Light -> { themes with light = theme }
  | Dark -> { themes with dark = theme }

let themes = List.fold_left set default
