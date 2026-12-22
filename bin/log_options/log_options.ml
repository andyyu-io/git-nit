open Cmdliner

let docs = Manpage.s_common_options

let format env =
  Arg.(
    value
    & opt (enum [ ("text", Logging.Text); ("json", Logging.Json) ]) Text
    & info [ "log-format" ] ~docs ~docv:"FORMAT"
        ~env:(Cmd.Env.info (Format.asprintf "%s_FORMAT" env))
        ~doc:
          "Write logs to stderr as $(docv): $(b,text), or $(b,json) for one \
           object a line.")

let setup ~env =
  let level = Logs_cli.level ~env:(Cmd.Env.info env) ~docs () in
  let format = format env in
  Term.(const (fun format level -> Logging.setup format level) $ format $ level)
