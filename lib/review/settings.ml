open Model
open Types

let keymap cx =
  Git.config_section (Context.repo cx) Key_action.section |> Keys.keymap

let themes cx =
  Git.config_section (Context.repo cx) Appearance.section |> Themes.themes

let stored_port cx =
  match Git.config_value (Context.repo cx) Port.setting with
  | None -> None
  | Some value -> (
      match Port.of_string value with
      | Some port -> Some port
      | None -> Error.fail (Invalid_port value))

let store_port cx port =
  Git.set_local_config (Context.repo cx) Port.setting
    (Format.asprintf "%a" Port.pp port);
  Log.info @@ fun m ->
  m "stored the port in git config" ~tags:Logs.Tag.(empty |> add Log.port port)
