open Indexer

module Log =
  (val Logging.source "lsp2scip.progress" ~doc:"How far indexing has got")

let indexed_field = Logging.int "indexed" ~doc:"How many files are done."
let files_field = Logging.int "files" ~doc:"How many files there are to index."
let seconds_between_logs = 5.

let log ({ indexed; total } : Lsp_index.progress) =
  Log.app (fun m ->
      m "indexing files"
        ~tags:
          Logs.Tag.(empty |> add indexed_field indexed |> add files_field total))

(* Logs the first and the last, and between them at most one every
   [seconds_between_logs]. *)
let log_now_and_then () =
  let since_last = ref None in
  let is_due () =
    match !since_last with
    | None -> true
    | Some elapsed ->
        Mtime.Span.to_float_ns (elapsed ()) >= seconds_between_logs *. 1e9
  in
  fun (progress : Lsp_index.progress) ->
    if is_due () || Int.equal progress.indexed progress.total then begin
      since_last := Some (Logging.stopwatch ());
      log progress
    end

let draw status ({ indexed; total } : Lsp_index.progress) =
  Status_line.show status
    (Format.asprintf "indexing: %d/%d files" indexed total)

let on_terminal () =
  Unix.isatty Unix.stderr
  &&
  match Sys.getenv_opt "TERM" with
  | None | Some ("" | "dumb") -> false
  | Some _ -> true

let with_shown ({ format; level } : Log_options.t) status f =
  match (level, format) with
  | None, (Text | Json) -> f ignore
  | Some _, Text when on_terminal () ->
      Fun.protect
        ~finally:(fun () -> Status_line.clear status)
        (fun () -> f (draw status))
  | Some _, (Text | Json) -> f (log_now_and_then ())
