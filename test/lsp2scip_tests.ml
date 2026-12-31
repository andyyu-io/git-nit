open Fixtures

(* The lsp2scip command, run with the real ocamllsp. *)

let exe = Filename.concat (Sys.getcwd ()) "../bin/lsp2scip/lsp2scip.exe"

type result = { code : int; printed : string }

let lsp2scip dir args =
  let file = Filename.temp_file "lsp2scip" ".out" in
  let code =
    Sys.command
      (Format.asprintf "cd %s && %s %s > %s 2>&1" (Filename.quote dir)
         (Filename.quote exe)
         (String.concat " " (List.map Filename.quote args))
         (Filename.quote file))
  in
  let printed = In_channel.with_open_text file In_channel.input_all in
  Sys.remove file;
  { code; printed }

let languages =
  [ "--language"; "ml=ocaml"; "--language"; "mli=ocaml.interface" ]

let read_index dir : Scip_proto.index =
  let bytes =
    In_channel.with_open_bin
      (Filename.concat dir "index.scip")
      In_channel.input_all
  in
  Scip_proto.decode_pb_index (Pbrt.Decoder.of_string bytes)

let index dir =
  let { code; printed } = lsp2scip dir (languages @ [ "--"; "ocamllsp" ]) in
  if code <> 0 then Alcotest.failf "lsp2scip exited %d: %s" code printed;
  read_index dir

let show_occurrence path (o : Scip_proto.occurrence) =
  Format.asprintf "%s %s roles %ld" path
    (String.concat ":" (List.map Int32.to_string o.range))
    o.symbol_roles

let it_writes_a_scip_index () =
  Lsp_index_tests.with_built_project @@ fun dir ->
  let index = index dir in
  Alcotest.(check (list string))
    "documents"
    [ "caller.ml ocaml"; "library.ml ocaml"; "library.mli ocaml.interface" ]
    (List.map
       (fun (d : Scip_proto.document) ->
         Format.asprintf "%s %s" d.relative_path d.language)
       index.documents);
  let greet = "lsp2scip . . . `library.ml`/`0:4`." in
  Alcotest.(check (list string))
    "greet's occurrences"
    [
      "caller.ml 0:23:28 roles 0";
      "caller.ml 3:34:39 roles 0";
      "library.ml 0:4:9 roles 1";
      "library.mli 0:4:9 roles 64";
    ]
    (List.concat_map
       (fun (d : Scip_proto.document) ->
         List.filter_map
           (fun (o : Scip_proto.occurrence) ->
             if String.equal o.symbol greet then
               Some (show_occurrence d.relative_path o)
             else None)
           d.occurrences)
       index.documents);
  Alcotest.(check (list string))
    "greet's name" [ "greet" ]
    (List.concat_map
       (fun (d : Scip_proto.document) ->
         List.filter_map
           (fun (s : Scip_proto.symbol_information) ->
             if String.equal s.symbol greet then Some s.display_name else None)
           d.symbols)
       index.documents);
  Alcotest.(check (list string))
    "what greet is"
    [ {|```ocaml
string -> string
```|} ]
    (List.concat_map
       (fun (d : Scip_proto.document) ->
         List.concat_map
           (fun (s : Scip_proto.symbol_information) ->
             if String.equal s.symbol greet then s.documentation else [])
           d.symbols)
       index.documents)

let it_writes_the_servers_errors () =
  Lsp_index_tests.with_project @@ fun dir ->
  let first_error (d : Scip_proto.document) =
    d.occurrences
    |> List.concat_map (fun (o : Scip_proto.occurrence) -> o.diagnostics)
    |> List.find_map @@ fun (e : Scip_proto.diagnostic) ->
       match e.severity with
       | Error -> Some d.relative_path
       | Warning | Information | Hint | Unspecified_severity -> None
  in
  Alcotest.(check (list string))
    "documents with errors"
    [ "caller.ml"; "library.ml"; "library.mli" ]
    (List.filter_map first_error (index dir).documents)

let check_failure name dir args ~code expected =
  let result = lsp2scip dir args in
  Alcotest.(check int) name code result.code;
  if not (Str_contains.contains result.printed expected) then
    Alcotest.failf "%s: expected %S in %s" name expected result.printed

let a_failure_says_why () =
  with_repo @@ fun dir ->
  let server = [ "--"; "ocamllsp" ] in
  check_failure "no files" dir (languages @ server) ~code:123
    "git tracks no files ending in `.ml`, `.mli`";
  check_failure "a malformed language" dir
    ([ "--language"; "ml" ] @ server)
    ~code:124 "expected EXTENSION=LANGUAGE_ID";
  check_failure "no jobs" dir
    (languages @ [ "--jobs"; "0" ] @ server)
    ~code:124 "expected a number from 1";
  check_failure "no languages" dir server ~code:124 "--language";
  check_failure "no server" dir languages ~code:124 "SERVER"

let an_unwritable_output_says_why () =
  Lsp_index_tests.with_built_project @@ fun dir ->
  check_failure "no such directory" dir
    (languages @ [ "--output"; "missing/index.scip"; "--"; "ocamllsp" ])
    ~code:123 "missing/index.scip: No such file or directory"

let tests =
  [
    case "it writes a SCIP index" it_writes_a_scip_index;
    case "it writes the server's errors" it_writes_the_servers_errors;
    case "a failure says why" a_failure_says_why;
    case "an unwritable output says why" an_unwritable_output_says_why;
  ]
