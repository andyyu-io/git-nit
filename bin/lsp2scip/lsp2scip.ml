open Cmdliner
open Model
open Indexer

let version = Option.value Built_from.v ~default:"unknown"
let status = Status_line.create ()

let write_index logs root output languages jobs command =
  Eio_main.run @@ fun stdenv ->
  let proc = Eio.Stdenv.process_mgr stdenv in
  let fs = Eio.Stdenv.fs stdenv in
  Eio.Switch.run @@ fun sw ->
  let repo = Git.discover ~sw proc root in
  let index =
    Progress.with_shown logs status @@ fun on_progress ->
    Lsp_index.index proc ~clock:(Eio.Stdenv.clock stdenv) ~fs repo
      { command; languages } ~jobs ~on_progress
  in
  Scip_index.write fs output ~tool:"lsp2scip" ~version ~root:(Git.root repo)
    index

let run logs root output languages jobs command =
  match write_index logs root output languages jobs command with
  | () -> Ok ()
  | exception Error.Error e -> Error (Error.message e)
  | exception Scip_index.Unwritable (path, reason) ->
      Error (Format.asprintf "%a: %s" Path.pp path (Fs.reason reason))

let path term = Term.(const Path.of_string $ term)

let root =
  path
    Arg.(
      value & opt dir "."
      & info [ "root" ] ~docv:"DIR"
          ~doc:"A directory in the git repository to index.")

let output =
  path
    Arg.(
      value & opt string "index.scip"
      & info [ "output" ] ~docv:"FILE" ~doc:"Where to write the index.")

let language =
  let parse text : (Lsp_index.language, string) result =
    match String.split_on_char '=' text with
    | [ extension; id ] when extension <> "" && id <> "" -> Ok { extension; id }
    | _ -> Error "expected EXTENSION=LANGUAGE_ID, such as ml=ocaml"
  in
  let pp ppf ({ extension; id } : Lsp_index.language) =
    Format.fprintf ppf "%s=%s" extension id
  in
  Arg.conv' ~docv:"EXTENSION=LANGUAGE_ID" (parse, pp)

let languages =
  Arg.(
    non_empty & opt_all language []
    & info [ "language" ] ~docv:"EXTENSION=LANGUAGE_ID"
        ~doc:
          "Index files with this extension, as this language id. Can be \
           repeated.")

let jobs =
  let parse text =
    match int_of_string_opt text with
    | Some n when n > 0 -> Ok n
    | Some _ | None -> Error "expected a number from 1"
  in
  Arg.(
    value
    & opt (conv' ~docv:"N" (parse, Format.pp_print_int)) 1
    & info [ "jobs" ] ~docv:"N" ~doc:"How many servers to run at once.")

let command =
  Arg.(
    non_empty & pos_all string []
    & info [] ~docv:"SERVER" ~doc:"The language server's command, after --.")

let () =
  exit
    (Cmd.eval_result
       (Cmd.v
          (Cmd.info "lsp2scip" ~version
             ~doc:
               "Write a SCIP index of a project by asking its language server."
             ~man:
               [
                 `S Manpage.s_description;
                 `P
                   "Indexes the files git tracks, as they are in the working \
                    tree. The project must be built first if its server needs \
                    that, as ocamllsp does.";
                 `S Manpage.s_examples;
                 `Pre
                   "lsp2scip --jobs 8 --language ml=ocaml --language \
                    mli=ocaml.interface -- ocamllsp";
               ])
          Term.(
            const run
            $ Log_options.setup_writing ~env:"LSP2SCIP_LOG"
                ~write:(Status_line.print_above status)
            $ root $ output $ languages $ jobs $ command)))
