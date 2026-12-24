open Model
open Types

let keymap session =
  Git.config_section (Context.repo session) Key_action.section |> Keys.keymap

let themes session =
  Git.config_section (Context.repo session) Appearance.section |> Themes.themes

let stored_port session =
  match Git.config_value (Context.repo session) Port.setting with
  | None -> None
  | Some value -> (
      match Port.of_string value with
      | Some port -> Some port
      | None -> Error.fail (Invalid_port value))

let store_port session port =
  Git.set_local_config (Context.repo session) Port.setting
    (Format.asprintf "%a" Port.pp port);
  Log.info @@ fun m ->
  m "stored the port in git config" ~tags:Logs.Tag.(empty |> add Log.port port)
