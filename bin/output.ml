open Model
open Review
open Types

type format = Text | Json

let format_option ~default ~doc =
  let given =
    Cmdliner.Arg.(
      value
      & opt (some (enum [ ("text", Text); ("json", Json) ])) None
      & info [ "o"; "output" ] ~docv:"FORMAT" ~doc)
  in
  let choose = function Some format -> format | None -> default () in
  Cmdliner.Term.(const choose $ given)

let format =
  format_option
    ~default:(fun () -> if Unix.isatty Unix.stdout then Text else Json)
    ~doc:
      "Print the result as $(docv): $(b,text), for people, or $(b,json). The \
       default is text when stdout is a terminal and JSON when it isn't."

let format_of_shell_command =
  format_option
    ~default:(fun () -> Text)
    ~doc:
      "Print the result as $(docv): $(b,text), the default, which a shell can \
       run, or $(b,json)."

type 'a t = { json : 'a -> string; text : 'a Text.printer }

(* What people wrote can hold control characters, which a terminal would obey:
   only new lines and tabs are kept. *)
let printable =
  String.map @@ function
  | ('\n' | '\t') as c -> c
  | '\000' .. '\031' | '\127' -> '?'
  | c -> c

let rendered pp x = Format.asprintf "@[<v>%a@]" pp x |> printable

exception Closed_pipe

let print_line sink s =
  try Eio.Flow.copy_string (Format.asprintf "%s\n" s) sink
  with Eio.Io (Eio.Net.E (Connection_reset _), _) -> raise Closed_pipe

let print (stdenv : Eio_unix.Stdenv.base) format { json; text } x =
  let printed = match format with Json -> json x | Text -> rendered text x in
  print_line (Eio.Stdenv.stdout stdenv) printed

let print_note (stdenv : Eio_unix.Stdenv.base) format note =
  match format with
  | Text when Unix.isatty Unix.stdout ->
      Format.asprintf "git-nit: %s" note
      |> print_line (Eio.Stdenv.stderr stdenv)
  | Text | Json -> ()

let print_error (stdenv : Eio_unix.Stdenv.base) format e =
  match format with
  | Json ->
      Error.json e |> Yojson.Safe.to_string
      |> print_line (Eio.Stdenv.stdout stdenv)
  | Text -> print_line (Eio.Stdenv.stderr stdenv) (rendered Text.error e)

let json_list write xs =
  let b = Buffer.create 4096 in
  Atdgen_runtime.Oj_run.write_list write b xs;
  Buffer.contents b

let reviews =
  { json = json_list Api_j.write_review_summary; text = Text.reviews }

let review = { json = (fun r -> Api_j.string_of_review r); text = Text.review }

let review_detail =
  {
    json = (fun r -> Api_j.string_of_review_detail r);
    text = Text.review_detail;
  }

let thread = { json = (fun t -> Api_j.string_of_thread t); text = Text.thread }
let threads = { json = json_list Api_j.write_thread; text = Text.threads }
let draft = { json = (fun d -> Api_j.string_of_draft d); text = Text.draft }

let draft_entry =
  { json = (fun e -> Api_j.string_of_draft_entry e); text = Text.draft_entry }

let submitted =
  { json = (fun s -> Api_j.string_of_submitted s); text = Text.submitted }

let watch_event =
  { json = (fun e -> Api_j.string_of_watch_event e); text = Text.watch_event }

let serving =
  { json = (fun s -> Api_j.string_of_serving s); text = Text.serving }

let index_approval =
  let json ({ command; approved } : Text.index_approval) =
    `Assoc [ ("command", `String command); ("approved", `Bool approved) ]
    |> Yojson.Safe.to_string
  in
  { json; text = Text.index_approval }

let index_command =
  let json ({ command; permission } : Text.index_command) =
    let set_in =
      match command with
      | From_file _ -> Path.to_string Index_command.path
      | From_git_config _ -> "git config"
    in
    let permission =
      match permission with
      | Allowed -> "allowed"
      | Denied _ -> "denied"
      | Unanswered _ -> "unanswered"
    in
    `Assoc
      [
        ("command", `String (Indexes.command_line command));
        ("set_in", `String set_in);
        ("permission", `String permission);
      ]
    |> Yojson.Safe.to_string
  in
  { json; text = Text.index_command }

let index_setup =
  let json ({ command; git_config } : Indexes.setup) =
    `Assoc [ ("command", `String command); ("git_config", `String git_config) ]
    |> Yojson.Safe.to_string
  in
  { json; text = Text.index_setup }

let indexed =
  let json ({ commit; files; occurrences; errors } : Indexes.indexed) =
    let errors =
      errors |> Option.to_list
      |> List.map @@ fun errors ->
         ( "errors",
           Api_j.string_of_index_errors errors |> Yojson.Safe.from_string )
    in
    `Assoc
      ([
         ("commit", `String (Oid.to_string commit));
         ("files", `Int files);
         ("occurrences", `Int occurrences);
       ]
      @ errors)
    |> Yojson.Safe.to_string
  in
  { json; text = Text.indexed }

let locations = { json = json_list Api_j.write_location; text = Text.locations }
let hover = { json = json_list Api_j.write_symbol_docs; text = Text.hover }
