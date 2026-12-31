open Fixtures

(* The cmt2scip command, on the project that lsp2scip is tested with. *)

let exe = Filename.concat (Sys.getcwd ()) "../bin/cmt2scip/cmt2scip.exe"

type result = { code : int; printed : string }

let cmt2scip dir args =
  let file = Filename.temp_file "cmt2scip" ".out" in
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

let index dir =
  let { code; printed } = cmt2scip dir [] in
  if code <> 0 then Alcotest.failf "cmt2scip exited %d: %s" code printed;
  Lsp2scip_tests.read_index dir

let symbol path line byte =
  Format.asprintf "cmt2scip . . . `%s`/`%d:%d`." path line byte

let occurrences (index : Scip_proto.index) symbol =
  index.documents
  |> List.concat_map @@ fun (d : Scip_proto.document) ->
     d.occurrences
     |> List.filter (fun (o : Scip_proto.occurrence) ->
         String.equal o.symbol symbol)
     |> List.map (Lsp2scip_tests.show_occurrence d.relative_path)

let documentation (index : Scip_proto.index) symbol =
  index.documents
  |> List.concat_map (fun (d : Scip_proto.document) -> d.symbols)
  |> List.filter (fun (s : Scip_proto.symbol_information) ->
      String.equal s.symbol symbol)
  |> List.concat_map (fun (s : Scip_proto.symbol_information) ->
      s.documentation)

let names_resolve_across_files_and_scopes () =
  Lsp_index_tests.reading_built_project @@ fun dir ->
  let index = index dir in
  let check name symbol expected =
    Alcotest.(check (list string)) name expected (occurrences index symbol)
  in
  check "a value" (symbol "library.ml" 0 4)
    [
      "caller.ml 0:23:28 roles 0";
      "caller.ml 3:34:39 roles 0";
      "library.ml 0:4:9 roles 1";
      "library.mli 0:4:9 roles 64";
    ];
  check "First.t" (symbol "library.ml" 1 26)
    [
      "caller.ml 1:26:27 roles 0";
      "library.ml 1:26:27 roles 1";
      "library.mli 1:23:24 roles 64";
    ];
  check "a parameter" (symbol "library.ml" 0 10)
    [ "library.ml 0:10:14 roles 1"; "library.ml 0:28:32 roles 0" ];
  check "the outer a" (symbol "caller.ml" 4 19)
    [ "caller.ml 4:19:20 roles 1"; "caller.ml 4:36:37 roles 0" ];
  check "the inner a" (symbol "caller.ml" 4 32)
    [ "caller.ml 4:32:33 roles 1"; "caller.ml 4:45:46 roles 0" ];
  check "a file's module" (symbol "library.ml" 0 0)
    [
      "caller.ml 0:15:22 roles 0";
      "caller.ml 1:12:19 roles 0";
      "caller.ml 2:13:20 roles 0";
      "caller.ml 3:26:33 roles 0";
      "caller.ml 5:12:19 roles 0";
      "library.ml 0:0:0 roles 1";
      "library.mli 0:0:0 roles 64";
    ]

let definitions_say_what_they_are () =
  Lsp_index_tests.reading_built_project @@ fun dir ->
  let index = index dir in
  let check name symbol expected =
    Alcotest.(check (list string))
      name [ expected ]
      (documentation index symbol)
  in
  check "a value" (symbol "library.ml" 0 4) {|```ocaml
string -> string
```|};
  check "documented in the interface" (symbol "library.ml" 4 4)
    {|```ocaml
point -> int
```
***
Adds {b both}.|};
  check "a local" (symbol "caller.ml" 4 19) {|```ocaml
int
```|}

let another_modules_type_can_be_extended () =
  Lsp_index_tests.with_project @@ fun dir ->
  write dir "extension.ml" "type Format.stag += Mark of int\n";
  sh dir "git add extension.ml";
  Lsp_index_tests.build dir;
  Alcotest.(check (list string))
    "an extension" [ "extension.ml" ]
    ((index dir).documents
    |> List.map (fun (d : Scip_proto.document) -> d.relative_path)
    |> List.filter (String.equal "extension.ml"))

let a_file_changed_since_the_build_has_an_error () =
  Lsp_index_tests.with_built_project @@ fun dir ->
  write dir "caller.ml" "let changed = 1\n";
  let with_errors =
    (index dir).documents
    |> List.filter (fun (d : Scip_proto.document) ->
        List.exists
          (fun (o : Scip_proto.occurrence) -> o.diagnostics <> [])
          d.occurrences)
    |> List.map (fun (d : Scip_proto.document) -> d.relative_path)
  in
  Alcotest.(check (list string)) "with errors" [ "caller.ml" ] with_errors

let check_failure name dir args expected =
  let { code; printed } = cmt2scip dir args in
  Alcotest.(check int) name 123 code;
  if not (Str_contains.contains printed expected) then
    Alcotest.failf "%s: expected %S in %s" name expected printed

let a_failure_says_why () =
  Lsp_index_tests.with_project @@ fun dir ->
  check_failure "not built" dir [] "build the project with `dune build` first";
  sh dir "mkdir -p _build/default && echo no > _build/default/a.cmt";
  check_failure "cut short" dir [] "a.cmt` isn't from OCaml";
  write dir "_build/default/a.cmt" "Caml1999T001 and the rest";
  check_failure "another OCaml" dir [] "a.cmt` isn't from OCaml"

let an_unwritable_output_says_why () =
  Lsp_index_tests.reading_built_project @@ fun dir ->
  check_failure "no such directory" dir
    [ "--output"; "missing/index.scip" ]
    "missing/index.scip: No such file or directory"

let tests =
  [
    case "names resolve across files and scopes"
      names_resolve_across_files_and_scopes;
    case "definitions say what they are" definitions_say_what_they_are;
    case "another module's type can be extended"
      another_modules_type_can_be_extended;
    case "a file changed since the build has an error"
      a_file_changed_since_the_build_has_an_error;
    case "a failure says why" a_failure_says_why;
    case "an unwritable output says why" an_unwritable_output_says_why;
  ]
