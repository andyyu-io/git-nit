open Fixtures

(* What the commands and the server log, read from the commands' stderr or, in
   this process, from [Logging.setup]'s [write]. *)

type run = { code : int; out : string; err : string }

let run ?(env = []) exe dir args =
  let out = Filename.temp_file "git-nit-logs" ".out" in
  let err = Filename.temp_file "git-nit-logs" ".err" in
  let variables =
    List.map (fun (k, v) -> Format.asprintf "%s=%s" k (Filename.quote v)) env
  in
  let code =
    Sys.command
      (Format.asprintf
         "cd %s && env -u GIT_NIT_AUTHOR -u GIT_NIT_AGENT -u GIT_NIT_LOG -u \
          GIT_NIT_LOG_FORMAT -u LSP2SCIP_LOG -u LSP2SCIP_LOG_FORMAT \
          GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 %s %s %s > %s 2> \
          %s"
         (Filename.quote dir)
         (String.concat " " variables)
         (Filename.quote exe)
         (String.concat " " (List.map Filename.quote args))
         (Filename.quote out) (Filename.quote err))
  in
  let read file =
    let text = In_channel.with_open_text file In_channel.input_all in
    Sys.remove file;
    text
  in
  { code; out = read out; err = read err }

let git_nit ?env dir args =
  let r = run ?env Cli_tests.exe dir (args @ [ "--as"; "you" ]) in
  Alcotest.(check int) "exit code" 0 r.code;
  r

let string = Alcotest.string
let strings = Alcotest.(list string)
let lines text = List.filter (fun l -> l <> "") (String.split_on_char '\n' text)
let json_lines text = List.map json_object (lines text)
let messages logs = List.map (field "message") logs

let the_one message logs =
  match
    List.filter
      (fun log ->
        String.equal (field "message" log) (Format.asprintf "%S" message))
      logs
  with
  | [ log ] -> log
  | found -> Alcotest.failf "%d logs say %S" (List.length found) message

let secret = "please keep this out of the logs"

let nothing_by_default () =
  with_repo @@ fun dir ->
  let r = git_nit dir [ "review"; "request"; "Change a" ] in
  Alcotest.check string "stderr" "" r.err;
  ignore (json_object r.out)

let info_says_what_changed () =
  with_repo @@ fun dir ->
  let json = [ "-v"; "--log-format"; "json" ] in
  let requested = git_nit dir ([ "review"; "request"; "Change a" ] @ json) in
  Alcotest.check strings "request"
    [ {|"migrated the database"|}; {|"requested a review"|} ]
    (messages (json_lines requested.err));
  let log = the_one "requested a review" (json_lines requested.err) in
  Alcotest.check string "level" {|"info"|} (field "level" log);
  Alcotest.check string "source" {|"git-nit.review"|} (field "source" log);
  Alcotest.check string "a number stays one" "1" (field "review" log);
  Alcotest.check string "branch" {|"feature"|} (field "branch" log);
  let shown = git_nit dir ([ "review"; "show"; "1" ] @ json) in
  Alcotest.check string "reading changes nothing" "" shown.err

let what_people_wrote_is_not_logged () =
  with_repo @@ fun dir ->
  ignore (git_nit dir [ "review"; "request"; secret; "-m"; secret ]);
  let r =
    git_nit dir [ "thread"; "start"; "1"; "a.txt"; "2"; "-m"; secret; "-vv" ]
  in
  Alcotest.(check bool)
    "statements are logged" true
    (Str_contains.contains r.err "INSERT INTO");
  Alcotest.(check bool)
    "the text isn't" false
    (Str_contains.contains r.err secret)

let the_environment_sets_the_level_and_format () =
  with_repo @@ fun dir ->
  let env = [ ("GIT_NIT_LOG", "info"); ("GIT_NIT_LOG_FORMAT", "json") ] in
  let r = git_nit ~env dir [ "review"; "request"; "Change a" ] in
  ignore (the_one "requested a review" (json_lines r.err));
  let quiet = git_nit ~env dir [ "review"; "close"; "1"; "--merged"; "-q" ] in
  Alcotest.check string "an option wins" "" quiet.err

let bad_options_fail () =
  with_repo @@ fun dir ->
  let code args = (run Cli_tests.exe dir ("review" :: "list" :: args)).code in
  Alcotest.(check int) "level" 124 (code [ "--verbosity"; "loud" ]);
  Alcotest.(check int) "format" 124 (code [ "--log-format"; "xml" ])

let lsp2scip dir options =
  let r =
    run Lsp2scip_tests.exe dir
      (options @ Lsp2scip_tests.languages @ [ "--"; "ocamllsp" ])
  in
  Alcotest.(check int) "exit code" 0 r.code;
  Alcotest.check string "stdout" "" r.out;
  r

let lsp2scip_logs_too () =
  Lsp_index_tests.with_built_project @@ fun dir ->
  let r = lsp2scip dir [ "-v"; "--log-format"; "json" ] in
  let logs = json_lines r.err in
  Alcotest.check strings "messages"
    [
      {|"indexing the repository"|};
      {|"indexing files"|};
      {|"indexing files"|};
      {|"indexed the repository"|};
      {|"wrote the index"|};
    ]
    (messages logs);
  Alcotest.check string "files" "3"
    (field "files" (the_one "indexed the repository" logs))

let lsp2scip_shows_progress_by_default () =
  Lsp_index_tests.with_built_project @@ fun dir ->
  let r = lsp2scip dir [] in
  Alcotest.(check bool)
    "nothing for a terminal" false
    (String.exists (fun c -> c = '\r' || c = '\027') r.err);
  let logs = json_lines (lsp2scip dir [ "--log-format"; "json" ]).err in
  Alcotest.check strings "messages"
    [ {|"indexing files"|}; {|"indexing files"|} ]
    (messages logs);
  Alcotest.(check int) "lines of text" 2 (List.length (lines r.err));
  Alcotest.check strings "indexed" [ "0"; "3" ]
    (List.map (field "indexed") logs);
  Alcotest.check strings "files" [ "3"; "3" ] (List.map (field "files") logs);
  Alcotest.check string "quiet" "" (lsp2scip dir [ "-q" ]).err

let lsp2scip_warns_of_errors () =
  Lsp_index_tests.with_project @@ fun dir ->
  let logs = json_lines (lsp2scip dir [ "--log-format"; "json" ]).err in
  let warning =
    the_one "the language server found errors, so names may be missing" logs
  in
  Alcotest.check string "path" {|"caller.ml"|} (field "path" warning);
  Alcotest.(check bool)
    "says why" true
    (Str_contains.contains (field "error" warning) "dune build")

(* The lines logged in this process while [f] runs. *)
let logged format level f =
  let written = ref [] in
  Logging.setup ~write:(fun line -> written := line :: !written) format level;
  Fun.protect
    ~finally:(fun () ->
      Logs.set_reporter Logs.nop_reporter;
      Logs.set_level (Some Warning))
    f;
  List.rev !written

module Log = (val Logging.source "test" ~doc:"These tests")

let words = Logging.string "words" ~doc:"Any text."

(* A library's own source and tag. *)
module Library = (val Logs.src_log (Logs.Src.create "library"))

let foreign = Logs.Tag.def "foreign" Format.pp_print_bool

(* Drops the time a line starts with. *)
let untimed line =
  match String.index_opt line ' ' with
  | Some i -> String.sub line (i + 1) (String.length line - i - 1)
  | None -> Alcotest.failf "no time in %s" line

let text_stays_on_one_line () =
  let log value = Log.info (fun m -> m "said" [ words value ]) in
  Alcotest.check strings "lines"
    [
      "INFO test: said words=plain";
      {|INFO test: said words="two words"|};
      {|INFO test: said words="two\nlines"|};
      {|INFO test: said words=""|};
    ]
    (List.map untimed
       ( logged Text (Some Info) @@ fun () ->
         List.iter log [ "plain"; "two words"; {|two
lines|}; "" ] ))

let a_log_that_is_off_computes_nothing () =
  let computed = ref false in
  let written =
    logged Text (Some Info) @@ fun () ->
    Log.debug (fun m ->
        computed := true;
        m "said" [])
  in
  Alcotest.check strings "lines" [] written;
  Alcotest.(check bool) "computed" false !computed

let a_librarys_tag_is_text () =
  match
    logged Json (Some Info) @@ fun () ->
    Library.warn (fun m -> m "said" ~tags:Logs.Tag.(empty |> add foreign true))
  with
  | [ line ] ->
      Alcotest.check string "tag" {|"true"|}
        (field "foreign" (json_object line))
  | lines -> Alcotest.failf "expected one line, got %d" (List.length lines)

let a_field_every_line_has_fails () =
  match Logging.string "message" ~doc:"Taken." with
  | (_ : string -> Logging.field) -> Alcotest.fail "expected Invalid_argument"
  | exception Invalid_argument _ -> ()

let libraries_are_held_to_warnings () =
  ignore
    ( logged Text (Some Debug) @@ fun () ->
      List.iter
        (fun source ->
          let name = Logs.Src.name source in
          if
            String.starts_with ~prefix:"cohttp" name
            || String.starts_with ~prefix:"caqti" name
          then
            Alcotest.check string name "warning"
              (Logs.level_to_string (Logs.Src.level source)))
        (Logs.Src.list ()) )

let a_request_numbers_its_logs () =
  let logs =
    List.map json_object
      ( logged Json (Some Debug) @@ fun () ->
        Server_tests.with_server @@ fun s ->
        ignore (s.call `GET "/api/reviews/9");
        ignore
          (s.call `POST "/api/reviews/1/batches"
             ~body:(Format.asprintf {|{"verdict":"comment","body":%S}|} secret))
      )
  in
  let refused = the_one "refused a request" logs in
  Alcotest.check string "refused" "1" (field "request" refused);
  Alcotest.check string "why" {|"review_not_found"|} (field "refusal" refused);
  Alcotest.check string "the change says its request" "2"
    (field "request" (the_one "submitted a batch" logs));
  List.iter
    (fun log ->
      List.iter
        (fun (name, value) ->
          if Str_contains.contains (Yojson.Safe.to_string value) secret then
            Alcotest.failf "%s has the text of a comment" name)
        log)
    logs

let break_database dir =
  let db = Sqlite3.db_open (Filename.concat dir ".git/git-nit.db") in
  Sqlite3.Rc.check (Sqlite3.exec db "DROP TABLE viewed_files");
  ignore (Sqlite3.db_close db)

let a_failure_is_logged_once () =
  let logs =
    List.map json_object
      ( logged Json (Some Warning) @@ fun () ->
        Server_tests.with_server @@ fun s ->
        break_database s.dir;
        match s.call `GET "/api/reviews/1/viewed" with
        | _ -> Alcotest.fail "expected the connection to end"
        | exception (End_of_file | Eio.Io _ | Failure _) -> () )
  in
  Alcotest.check strings "messages"
    [ {|"failed to answer a request"|} ]
    (messages logs);
  let log = the_one "failed to answer a request" logs in
  Alcotest.check string "level" {|"error"|} (field "level" log);
  Alcotest.check string "target" {|"/api/reviews/1/viewed"|}
    (field "target" log)

let tests =
  [
    case "nothing by default" nothing_by_default;
    case "info says what changed" info_says_what_changed;
    case "what people wrote is not logged" what_people_wrote_is_not_logged;
    case "the environment sets the level and format"
      the_environment_sets_the_level_and_format;
    case "bad options fail" bad_options_fail;
    case "lsp2scip logs too" lsp2scip_logs_too;
    case "lsp2scip shows progress by default" lsp2scip_shows_progress_by_default;
    case "lsp2scip warns of errors" lsp2scip_warns_of_errors;
    case "text stays on one line" text_stays_on_one_line;
    case "a log that is off computes nothing" a_log_that_is_off_computes_nothing;
    case "a library's tag is text" a_librarys_tag_is_text;
    case "a field every line has fails" a_field_every_line_has_fails;
    case "libraries are held to warnings" libraries_are_held_to_warnings;
    case "a request numbers its logs" a_request_numbers_its_logs;
    case "a failure is logged once" a_failure_is_logged_once;
  ]
