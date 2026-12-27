open Cmdliner
open Model

let version = Option.value Built_from.v ~default:"unknown"

let absolute root =
  match Fs.canonicalize root with
  | Some root -> root
  | None -> Format.kasprintf failwith "%a isn't a directory" Path.pp root

let write_index root output =
  Eio_main.run @@ fun stdenv ->
  let fs = Eio.Stdenv.fs stdenv in
  Eio.Switch.run @@ fun sw ->
  let repo = Git.discover ~sw (Eio.Stdenv.process_mgr stdenv) root in
  Cmt_index.index ~fs repo ~root:(absolute root)
  |> Scip_index.write fs output ~tool:"cmt2scip" ~version ~root:(Git.root repo)

let run () root output =
  match write_index root output with
  | () -> Ok ()
  | exception Error.Error e -> Error (Error.message e)
  | exception Cmt_index.Failed failure -> Error (Cmt_index.message failure)
  | exception Scip_index.Unwritable (path, reason) ->
      Error (Format.asprintf "%a: %s" Path.pp path (Fs.reason reason))

let path term = Term.(const Path.of_string $ term)

let root =
  path
    Arg.(
      value & opt dir "."
      & info [ "root" ] ~docv:"DIR"
          ~doc:
            "The dune project to index: the directory in a git repository that \
             has its $(b,_build).")

let output =
  path
    Arg.(
      value & opt string "index.scip"
      & info [ "output" ] ~docv:"FILE" ~doc:"Where to write the index.")

let () =
  exit
    (Cmd.eval_result
       (Cmd.v
          (Cmd.info "cmt2scip" ~version
             ~doc:"Write a SCIP index of an OCaml project that dune has built."
             ~man:
               [
                 `S Manpage.s_description;
                 `P
                   "Indexes the files git tracks from the .cmt files that \
                    $(b,dune build) leaves, which is much faster than asking \
                    ocamllsp through $(b,lsp2scip). The project must be built \
                    with the version of OCaml that cmt2scip was.";
                 `S Manpage.s_examples;
                 `Pre "dune build && cmt2scip --output index.scip";
               ])
          Term.(
            const run $ Log_options.setup ~env:"CMT2SCIP_LOG" $ root $ output)))
