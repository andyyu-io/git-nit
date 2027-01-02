open Model
open Navigation
open Review
open Database
open Types
open Fixtures

(* [git nit index run], with SCIP files as indexers write them. *)

let single_line line start end_ =
  Scip_proto.Single_line_range
    (Scip_proto.make_single_line_range ~line:(Int32.of_int line)
       ~start_character:(Int32.of_int start) ~end_character:(Int32.of_int end_)
       ())

let occurrence ?(role = Symbol_role.Reference) symbol (line, start, end_) =
  Scip_proto.make_occurrence ~symbol
    ~typed_range:(single_line line start end_)
    ~symbol_roles:(Scip.role_bits role) ()

let document ?(encoding = Scip_proto.Utf16_code_unit_offset_from_line_start)
    ?(symbols = []) path occurrences =
  Scip_proto.make_document ~relative_path:path ~occurrences ~symbols
    ~position_encoding:encoding ()

let scip_index root documents =
  let encoder = Pbrt.Encoder.create () in
  Scip_proto.encode_pb_index
    (Scip_proto.make_index
       ~metadata:
         (Scip_proto.make_metadata
            ~project_root:(Format.asprintf "file://%s" root)
            ())
       ~documents ())
    encoder;
  Pbrt.Encoder.to_string encoder

let set_command ?(approved = true) dir command =
  write dir command_path (Format.asprintf {|[index]
	command = "%s"
|} command);
  ignore
    (with_config dir (fun session -> Indexes.approve_command session ~approved))

let index dir =
  with_config dir @@ fun session ->
  Indexes.run session
    (Indexes.require_command session)
    ~log:(Eio.Flow.buffer_sink (Buffer.create 64))

(* Index with a command that writes files with these names and contents. *)
let index_files dir files =
  let out = Filename.concat dir ".git/scip" in
  sh dir "rm -rf .git/scip && mkdir .git/scip";
  List.iter (fun (name, contents) -> write out name contents) files;
  set_command dir (Format.asprintf "cp %s/* $SCIP_OUTDIR" out);
  index dir

let index_documents ?(root = "") dir documents =
  index_files dir
    [
      ( "one.scip",
        scip_index (Filename.concat (Unix.realpath dir) root) documents );
    ]

let diagnostic severity message =
  Scip_proto.make_occurrence ~typed_range:(single_line 0 0 0)
    ~diagnostics:[ Scip_proto.make_diagnostic ~severity ~message () ]
    ()

(* Two files, one with errors. *)
let index_with_errors dir =
  index_documents dir
    [
      document "a.txt"
        [ occurrence "a" (0, 0, 3); diagnostic Warning "only a warning" ];
      document "b.txt" [ diagnostic Error "broken"; diagnostic Error "again" ];
    ]

let query dir typ sql =
  Eio_main.run @@ fun stdenv ->
  Eio.Switch.run @@ fun sw ->
  let path = Index_store.path ~common_dir:(git_dir dir) in
  let module Connection =
    (val Caqti_eio.or_fail
           (Caqti_eio_unix.connect ~sw
              ~stdenv:(stdenv :> Caqti_eio.stdenv)
              (Uri.make ~scheme:"sqlite3" ~path:(Path.to_string path) ())))
  in
  Caqti_eio.or_fail
    (Connection.collect_list (Caqti.Templater.static typ sql) ())

(* Every occurrence stored for a commit, by default the one checked out, with
   the symbol it is of as a number, from 1 in each index. *)
let stored ?(commit = "HEAD") dir =
  List.map
    (fun (path, (line, start, end_), role, symbol) ->
      Format.asprintf "%s %d:%d-%d %s %s" path line start end_ role symbol)
    (query dir
       Caqti.Templater.T.(unit -->* t4 string (t3 int int int) string string)
       (Format.asprintf
          {|SELECT documents.path, line, start_character, end_character, role,
  '#' || (SELECT count(*) FROM symbols AS earlier
    WHERE earlier.code_index = symbols.code_index AND earlier.id <= symbols.id)
FROM occurrences
JOIN documents ON documents.id = occurrences.document
JOIN symbols ON symbols.id = occurrences.symbol
JOIN code_indexes ON code_indexes.id = documents.code_index
WHERE commit_oid = '%s'
ORDER BY documents.path, documents.id, line, start_character|}
          (git_out dir [ "rev-parse"; commit ])))

let strings = Alcotest.(check (list string))

let expect_error kind text f =
  match f () with
  | (_ : Indexes.indexed) -> Alcotest.failf "expected %s" kind
  | exception Error.Error e ->
      Alcotest.(check string) "error" kind (Error.kind e);
      if not (Str_contains.contains (Error.message e) text) then
        Alcotest.failf "expected %S in %s" text (Error.message e);
      ignore (Error.json e)

let it_stores_what_indexers_write () =
  with_repo @@ fun dir ->
  let web = Unix.realpath dir in
  let indexed =
    index_files dir
      [
        ( "one.scip",
          scip_index web
            [
              document "a.txt"
                [
                  occurrence ~role:Definition "shared" (0, 0, 3);
                  occurrence ~role:Declaration "shared" (1, 0, 3);
                  occurrence "local 1" (2, 0, 5);
                  occurrence "local 1" (2, 0, 5);
                  occurrence "" (3, 0, 4);
                ];
              document "b.txt" [ occurrence "local 1" (0, 1, 2) ];
              document "generated.txt" [ occurrence "shared" (0, 0, 1) ];
            ] );
        ( "two.scip",
          scip_index web [ document "b.txt" [ occurrence "shared" (0, 0, 3) ] ]
        );
        ("notes.txt", "not an index");
      ]
  in
  Alcotest.(check int) "files" 2 indexed.files;
  Alcotest.(check int) "occurrences" 5 indexed.occurrences;
  strings "stored"
    [
      "a.txt 1:1-4 d #1";
      "a.txt 2:1-4 c #1";
      "a.txt 3:1-6 r #2";
      "b.txt 1:2-3 r #3";
      "b.txt 1:1-4 r #1";
    ]
    (stored dir)

let errors_are_counted_and_replaced () =
  with_repo @@ fun dir ->
  let show : index_errors option -> string = function
    | None -> "none"
    | Some { files; files_with_errors; first } ->
        Format.asprintf "%d/%d %a: %s" files_with_errors files Path.pp
          first.path first.message
  in
  let stored () =
    with_config dir @@ fun session ->
    Indexes.errors session (Oid.of_string (git_out dir [ "rev-parse"; "HEAD" ]))
  in
  let check what expected (indexed : Indexes.indexed) =
    Alcotest.(check string) what expected (show indexed.errors);
    Alcotest.(check string) what expected (show (stored ()))
  in
  check "errors" "1/2 b.txt: broken" (index_with_errors dir);
  check "indexed again" "none" (index_documents dir [ document "b.txt" [] ])

let paths_are_from_the_repository () =
  with_repo @@ fun dir ->
  sh dir
    "mkdir 'a web' && echo x > 'a web/c.txt' && git add -A && git commit -q -m \
     web";
  let root = Filename.concat (Unix.realpath dir) "a%20web" in
  ignore
    (index_files dir
       [
         ( "web.scip",
           scip_index root [ document "c.txt" [ occurrence "c" (0, 0, 1) ] ] );
       ]);
  strings "stored" [ "a web/c.txt 1:1-2 r #1" ] (stored dir)

let positions_are_in_utf16 () =
  with_repo @@ fun dir ->
  write dir "a.txt" {|é𝒳z
|};
  sh dir "git commit -q -am accents";
  let z encoding start =
    ignore
      (index_documents dir
         [ document ~encoding "a.txt" [ occurrence "z" (0, start, start + 1) ] ]);
    strings "stored" [ "a.txt 1:4-5 r #1" ] (stored dir)
  in
  z Utf8_code_unit_offset_from_line_start 6;
  z Utf16_code_unit_offset_from_line_start 3;
  z Unspecified_position_encoding 3;
  z Utf32_code_unit_offset_from_line_start 2

let a_byte_that_isn't_utf8_counts_as_one () =
  with_repo @@ fun dir ->
  write dir "a.txt" "caf\xe9 z\n";
  sh dir "git commit -q -am latin1";
  ignore
    (index_documents dir
       [
         document ~encoding:Utf8_code_unit_offset_from_line_start "a.txt"
           [ occurrence "z" (0, 5, 6) ];
       ]);
  strings "stored" [ "a.txt 1:6-7 r #1" ] (stored dir)

let old_ranges_are_read () =
  with_repo @@ fun dir ->
  let old range =
    Scip_proto.make_occurrence ~symbol:"x"
      ~range:(List.map Int32.of_int range)
      ()
  in
  ignore
    (index_documents dir
       [ document "a.txt" [ old [ 0; 1; 2 ]; old [ 1; 0; 1; 3 ] ] ]);
  strings "stored" [ "a.txt 1:2-3 r #1"; "a.txt 2:1-4 r #1" ] (stored dir)

let a_name_over_several_lines_is_left_out () =
  with_repo @@ fun dir ->
  let spanning =
    Scip_proto.make_occurrence ~symbol:"wide"
      ~typed_range:
        (Scip_proto.Multi_line_range
           (Scip_proto.make_multi_line_range ~start_line:0l ~start_character:0l
              ~end_line:2l ~end_character:1l ()))
      ()
  in
  let indexed =
    index_documents dir
      [ document "a.txt" [ spanning; occurrence "x" (1, 0, 1) ] ]
  in
  Alcotest.(check int) "occurrences" 1 indexed.occurrences;
  strings "stored" [ "a.txt 2:1-2 r #1" ] (stored dir)

let relationships_are_stored () =
  with_repo @@ fun dir ->
  let dog =
    Scip_proto.make_symbol_information ~symbol:"dog"
      ~relationships:
        [
          Scip_proto.make_relationship ~symbol:"animal" ~is_implementation:true
            ~is_reference:true ();
          Scip_proto.make_relationship ~symbol:"kind" ~is_type_definition:true
            ();
          Scip_proto.make_relationship ~symbol:"mixin" ~is_definition:true ();
        ]
      ()
  in
  let documents = [ document ~symbols:[ dog ] "a.txt" [] ] in
  let file = scip_index (Unix.realpath dir) documents in
  ignore (index_files dir [ ("one.scip", file); ("two.scip", file) ]);
  strings "relationships"
    [
      "#2 defined_by #3";
      "#2 has_type #4";
      "#2 implements #1";
      "#2 referenced_with #1";
    ]
    (query dir
       Caqti.Templater.T.(unit -->* string)
       {|SELECT '#' || symbol || ' ' || relation || ' #' || other
FROM relationships
ORDER BY relation|})

let each_commit_has_its_latest_index () =
  with_repo @@ fun dir ->
  let index_x start =
    ignore
      (index_documents dir
         [ document "a.txt" [ occurrence "x" (0, start, start + 1) ] ])
  in
  index_x 0;
  index_x 1;
  strings "replaced" [ "a.txt 1:2-3 r #1" ] (stored dir);
  sh dir "git commit -q --allow-empty -m next";
  index_x 2;
  strings "this commit" [ "a.txt 1:3-4 r #1" ] (stored dir);
  strings "the one before" [ "a.txt 1:2-3 r #1" ] (stored ~commit:"HEAD~1" dir)

let locate ?(commit = "HEAD") dir query path (l, c) =
  let commit = Oid.of_string (git_out dir [ "rev-parse"; commit ]) in
  List.map
    (fun ({ path; range = { start; end_ } } : location) ->
      Format.asprintf "%a %a:%a-%a" Path.pp path Line.pp start.line Col.pp
        start.character Col.pp end_.character)
    ( with_config dir @@ fun session ->
      Indexes.locate session commit query ~encoding:Utf16
        ~path:(Path.of_string path)
        { line = line l; character = col c } )

let it_reads_a_real_indexer () =
  Lsp_index_tests.with_built_project @@ fun dir ->
  sh dir "echo _build > .gitignore && git add -A && git commit -q -m code";
  set_command dir
    (Format.asprintf
       "%s --output $SCIP_OUTDIR/ocaml.scip --language ml=ocaml --language \
        mli=ocaml.interface -- ocamllsp"
       Lsp2scip_tests.exe);
  Alcotest.(check int) "files" 3 (index dir).files;
  (* After [é𝒳], six bytes and three UTF-16 units. *)
  Alcotest.(check bool)
    "a use after accents" true
    (List.exists
       (String.starts_with ~prefix:"caller.ml 4:32-37 r ")
       (stored dir));
  let greet query = locate dir query "caller.ml" (4, 34) in
  strings "definition" [ "library.ml 1:5-10" ] (greet Definition);
  strings "declaration" [ "library.mli 1:5-10" ] (greet Declaration);
  strings "references"
    [ "caller.ml 1:24-29"; "caller.ml 4:32-37" ]
    (greet References);
  strings "definition from the declaration" [ "library.ml 1:5-10" ]
    (locate dir Definition "library.mli" (1, 5))

let the_four_questions () =
  with_repo @@ fun dir ->
  let animal =
    Scip_proto.make_symbol_information ~symbol:"dog"
      ~relationships:
        [
          Scip_proto.make_relationship ~symbol:"animal" ~is_implementation:true
            ~is_reference:true ();
        ]
      ()
  in
  ignore
    (index_documents dir
       [
         document "a.txt" ~symbols:[ animal ]
           [
             occurrence ~role:Definition "animal" (0, 0, 3);
             occurrence ~role:Definition "dog" (1, 0, 3);
             occurrence "dog" (2, 0, 5);
           ];
         document "b.txt"
           [
             occurrence ~role:Declaration "animal" (0, 0, 1);
             occurrence "animal" (0, 1, 3);
           ];
       ]);
  let on_animal query = locate dir query "b.txt" (1, 3) in
  strings "definition" [ "a.txt 1:1-4" ] (on_animal Definition);
  strings "declaration" [ "b.txt 1:1-2" ] (on_animal Declaration);
  strings "references, of the dog's too"
    [ "a.txt 3:1-6"; "b.txt 1:2-4" ]
    (on_animal References);
  strings "implementation" [ "a.txt 2:1-4" ] (on_animal Implementation);
  strings "references of the dog, of the animal's too"
    [ "a.txt 3:1-6"; "b.txt 1:2-4" ]
    (locate dir References "a.txt" (2, 1));
  strings "nothing implements the dog" []
    (locate dir Implementation "a.txt" (2, 1))

let which_symbol_is_at_a_position () =
  with_repo @@ fun dir ->
  ignore
    (index_documents dir
       [
         document "a.txt"
           [
             occurrence ~role:Definition "outer" (0, 0, 1);
             occurrence ~role:Definition "inner" (0, 1, 2);
             occurrence ~role:Definition "type" (0, 2, 3);
             occurrence "outer" (1, 0, 9);
             occurrence "inner" (1, 2, 4);
             occurrence "type" (1, 2, 4);
           ];
       ]);
  let definition at = locate dir Definition "a.txt" at in
  strings "the outer" [ "a.txt 1:1-2" ] (definition (2, 2));
  strings "both inner ones" [ "a.txt 1:2-3"; "a.txt 1:3-4" ] (definition (2, 3));
  strings "after the inner ones" [ "a.txt 1:1-2" ] (definition (2, 5));
  strings "after the outer" [] (definition (2, 10));
  strings "a file that isn't indexed" [] (locate dir Definition "b.txt" (1, 1))

let a_definition_may_be_elsewhere () =
  with_repo @@ fun dir ->
  let mixed =
    Scip_proto.make_symbol_information ~symbol:"mixed"
      ~relationships:
        [ Scip_proto.make_relationship ~symbol:"mixin" ~is_definition:true () ]
      ()
  in
  ignore
    (index_documents dir
       [
         document "a.txt" ~symbols:[ mixed ]
           [
             occurrence ~role:Declaration "external" (0, 0, 1);
             occurrence "external" (1, 0, 1);
             occurrence ~role:Definition "mixin" (0, 2, 3);
             occurrence "mixed" (1, 1, 3);
             occurrence "library" (2, 0, 1);
             occurrence "external" (3, 0, 1);
             occurrence "mixin" (3, 0, 1);
           ];
       ]);
  let definition at = locate dir Definition "a.txt" at in
  strings "only declared" [ "a.txt 1:1-2" ] (definition (2, 1));
  strings "defined by another" [ "a.txt 1:3-4" ] (definition (2, 2));
  strings "not in the repository" [] (definition (3, 1));
  strings "one declared, one defined"
    [ "a.txt 1:1-2"; "a.txt 1:3-4" ]
    (definition (4, 1))

let what_a_symbol_is () =
  with_repo @@ fun dir ->
  let signature language text = Scip_proto.make_signature ~language ~text () in
  let symbols =
    Scip_proto.
      [
        make_symbol_information ~symbol:"both"
          ~signature_documentation:(signature "rust" "fn both()")
          ~documentation:[ "Does *both*."; ""; "Twice." ]
          ();
        make_symbol_information ~symbol:"local 1"
          ~documentation:[ "```ts\nvar x: string\n```" ]
          ();
        make_symbol_information ~symbol:"bare"
          ~signature_documentation:(signature "" "") ();
      ]
  in
  let again =
    Scip_proto.make_symbol_information ~symbol:"both"
      ~documentation:[ "Another." ] ()
  in
  ignore
    (index_documents dir
       [
         document "a.txt" ~symbols
           [
             occurrence ~role:Definition "both" (0, 0, 3);
             occurrence "both" (1, 0, 3);
             occurrence "local 1" (1, 0, 3);
             occurrence ~role:Definition "bare" (2, 0, 3);
             occurrence "library" (3, 0, 3);
           ];
         document "b.txt" ~symbols:[ again ]
           [ occurrence "both" (0, 0, 3); occurrence "local 1" (1, 0, 3) ];
       ]);
  let head = Oid.of_string (git_out dir [ "rev-parse"; "HEAD" ]) in
  let hover path (l, c) =
    List.map
      (fun docs -> Api_j.string_of_symbol_docs docs)
      ( with_config dir @@ fun session ->
        Indexes.hover session head ~encoding:Utf16 ~path:(Path.of_string path)
          { line = line l; character = col c } )
  in
  let both =
    {|{"signature":{"language":"rust","text":"fn both()"},"documentation":"Does *both*.\n\nTwice."}|}
  in
  let local = {|{"documentation":"```ts\nvar x: string\n```"}|} in
  strings "a definition" [ both ] (hover "a.txt" (1, 2));
  strings "every symbol of a name" [ both; local ] (hover "a.txt" (2, 2));
  strings "a symbol with neither" [] (hover "a.txt" (3, 2));
  strings "a symbol that isn't described" [] (hover "a.txt" (4, 2));
  strings "no symbol" [] (hover "a.txt" (1, 4));
  strings "another file, as first described" [ both ] (hover "b.txt" (1, 2));
  strings "another file's local" [] (hover "b.txt" (2, 2))

let file_names dir path =
  let head = Oid.of_string (git_out dir [ "rev-parse"; "HEAD" ]) in
  with_config dir @@ fun session ->
  Indexes.names session head ~path:(Path.of_string path)

let names_are_what_has_an_answer () =
  with_repo @@ fun dir ->
  ignore
    (index_documents dir
       [
         document "a.txt"
           [
             occurrence ~role:Definition "defined" (1, 4, 7);
             occurrence "defined" (1, 0, 3);
             occurrence "library" (1, 0, 3);
             occurrence ~role:Declaration "declared" (0, 0, 3);
             occurrence ~role:Definition "whole file" (0, 0, 0);
             occurrence "wide" (1, 0, 11);
           ];
         document "a.txt" [ occurrence "library" (1, 0, 3) ];
         document "b.txt" [ occurrence "library" (0, 0, 3) ];
       ]);
  let names path = (file_names dir path).names in
  strings "in order, each once"
    [ "1:1-4"; "2:1-4"; "2:1-12"; "2:5-8" ]
    (List.map
       (fun ({ range = { start; end_ }; symbols = _ } : known_name) ->
         Format.asprintf "%a:%a-%a" Line.pp start.line Col.pp start.character
           Col.pp end_.character)
       (names "a.txt"));
  List.iter
    (fun ({ range = { start; end_ = _ }; symbols = _ } : known_name) ->
      let found =
        List.concat_map
          (fun query ->
            locate dir query "a.txt"
              (Line.to_one_based start.line, Col.to_one_based start.character))
          Symbol_query.[ Definition; Declaration; References ]
      in
      Alcotest.(check bool) "has an answer" true (found <> []))
    (names "a.txt");
  match names "none.txt" with
  | _ -> Alcotest.fail "expected file_not_found"
  | exception Error.Error (File_not_found _) -> ()

let names_share_symbols () =
  with_repo @@ fun dir ->
  let documents =
    [
      document "a.txt"
        [
          occurrence ~role:Definition "x" (0, 0, 1);
          occurrence ~role:Definition "local 1" (0, 2, 3);
          occurrence "x" (1, 0, 1);
          occurrence ~role:Declaration "x" (1, 0, 1);
          occurrence ~role:Definition "type" (1, 0, 1);
          occurrence "local 1" (1, 2, 3);
        ];
      document "b.txt"
        [ occurrence "x" (0, 0, 1); occurrence "local 1" (0, 2, 3) ];
    ]
  in
  ignore (index_documents dir documents);
  let a = file_names dir "a.txt" and b = file_names dir "b.txt" in
  let same_time what expected (a : file_names) (b : file_names) =
    Alcotest.(check bool)
      what expected
      (Time.compare a.indexed_at b.indexed_at = 0)
  in
  same_time "one index" true a b;
  (match
     List.map
       (fun (n : known_name) -> List.map Symbol_id.to_int n.symbols)
       (a.names @ b.names)
   with
  | [ [ x ]; [ local ]; both; [ local' ]; [ x' ]; [ other_local ] ] ->
      Alcotest.(check int) "x in another file" x x';
      Alcotest.(check int) "a local in its file" local local';
      Alcotest.(check bool) "a local of another file" false (local = other_local);
      Alcotest.(check int) "each symbol once" 2 (List.length both);
      Alcotest.(check bool) "x is one of them" true (List.mem x both)
  | _ -> Alcotest.fail "expected six names, one of them of two symbols");
  ignore (index_documents dir documents);
  same_time "indexed again" false a (file_names dir "a.txt")

let only_an_indexed_commit_answers () =
  with_repo @@ fun dir ->
  ignore
    (index_documents dir
       [ document "a.txt" [ occurrence ~role:Definition "x" (0, 0, 1) ] ]);
  sh dir "git commit -q --allow-empty -m next";
  strings "indexed" [ "a.txt 1:1-2" ]
    (locate ~commit:"HEAD~1" dir Definition "a.txt" (1, 1));
  match locate dir Definition "a.txt" (1, 1) with
  | _ -> Alcotest.fail "expected commit_not_indexed"
  | exception Error.Error (Commit_not_indexed _) -> ()

let an_invalid_file_fails () =
  with_repo @@ fun dir ->
  let check text documents =
    expect_error "invalid_scip_file" text @@ fun () ->
    index_documents dir documents
  in
  check "has a malformed range in `a.txt`"
    [ document "a.txt" [ Scip_proto.make_occurrence ~symbol:"x" () ] ];
  check "has a malformed range in `a.txt`"
    [ document "a.txt" [ occurrence "x" (-1, 0, 1) ] ];
  let utf8 = Scip_proto.Utf8_code_unit_offset_from_line_start in
  check "line 100 of `a.txt`"
    [ document ~encoding:utf8 "a.txt" [ occurrence "x" (99, 0, 1) ] ];
  check "line 1 of `a.txt`"
    [ document ~encoding:utf8 "a.txt" [ occurrence "x" (0, 0, 99) ] ];
  expect_error "invalid_scip_file" "isn't a SCIP index" (fun () ->
      index_files dir [ ("one.scip", "not protobuf") ]);
  expect_error "invalid_scip_file" "isn't in the repository" (fun () ->
      index_files dir [ ("one.scip", scip_index "/" []) ]);
  expect_error "invalid_scip_file" "isn't in the repository" @@ fun () ->
  index_files dir [ ("one.scip", scip_index "/nowhere/at/all" []) ]

(* From inside the repository, where an empty path would be the working
   directory. *)
let a_scip_file_without_a_root_is_refused () =
  with_repo @@ fun dir ->
  write dir ".git/one.scip" (scip_index "" []);
  set_command dir "cp .git/one.scip $SCIP_OUTDIR";
  let failure = Cli_tests.failure ~as_:"you" dir [ "index"; "run" ] in
  Alcotest.(check string)
    "problem" {|"outside_repository"|} (field "problem" failure)

let opening_doesn't_wait_for_a_write () =
  with_repo @@ fun dir ->
  ignore (index_documents dir []);
  Eio_main.run @@ fun stdenv ->
  Eio.Switch.run @@ fun sw ->
  let stdenv' = (stdenv :> Caqti_eio.stdenv) in
  let path = Index_store.path ~common_dir:(git_dir dir) in
  let writer = Db.open_ ~sw ~stdenv:stdenv' path in
  Db.write writer (fun (_ : Db.tx) ->
      Eio.Time.with_timeout_exn (Eio.Stdenv.clock stdenv) 2.0 @@ fun () ->
      Index_store.close (Index_store.open_ ~sw ~stdenv:stdenv' path));
  Db.close writer

let a_new_database_can_be_opened_at_once () =
  with_repo @@ fun dir ->
  Eio_main.run @@ fun stdenv ->
  Eio.Switch.run @@ fun sw ->
  let stdenv = (stdenv :> Caqti_eio.stdenv) in
  List.iter
    (fun round ->
      let path = Path.(git_dir dir / Format.asprintf "new-%d.db" round) in
      Eio.Fiber.List.iter
        (fun (_ : int) ->
          Index_store.close (Index_store.open_ ~sw ~stdenv path))
        (List.init 16 Fun.id))
    (List.init 10 Fun.id)

(* SQLite's busy timeout doesn't cover putting a new file in WAL mode. *)
let opening_a_new_database_waits_for_a_lock () =
  with_repo @@ fun dir ->
  Eio_main.run @@ fun stdenv ->
  Eio.Switch.run @@ fun sw ->
  let path = Path.(git_dir dir / "new.db") in
  let holder = Sqlite3.db_open (Path.to_string path) in
  let run sql = Sqlite3.Rc.check (Sqlite3.exec holder sql) in
  run "BEGIN IMMEDIATE";
  Eio.Fiber.both
    (fun () ->
      Index_store.close
        (Index_store.open_ ~sw ~stdenv:(stdenv :> Caqti_eio.stdenv) path))
    (fun () ->
      Eio.Time.sleep (Eio.Stdenv.clock stdenv) 0.2;
      run "ROLLBACK");
  ignore (Sqlite3.db_close holder : bool)

let index_size dir =
  (Unix.stat (Path.to_string (Index_store.path ~common_dir:(git_dir dir))))
    .st_size

let many_occurrences =
  document "a.txt" (List.init 5000 @@ fun line -> occurrence "x" (line, 0, 1))

let another_schema_is_replaced () =
  with_repo @@ fun dir ->
  let x = document "a.txt" [ occurrence "x" (0, 0, 1) ] in
  ignore (index_documents dir [ many_occurrences ]);
  let before = index_size dir in
  Eio_main.run (fun stdenv ->
      Eio.Switch.run @@ fun sw ->
      let db =
        Db.open_ ~sw
          ~stdenv:(stdenv :> Caqti_eio.stdenv)
          (Index_store.path ~common_dir:(git_dir dir))
      in
      Db.write db (fun tx ->
          Db.exec_script tx "ALTER TABLE documents RENAME COLUMN path TO file";
          Db.set_user_version tx 1);
      Db.close db);
  sh dir "git commit -q --allow-empty -m next";
  ignore (index_documents dir [ x ]);
  strings "this commit" [ "a.txt 1:1-2 r #1" ] (stored dir);
  strings "the one before" [] (stored ~commit:"HEAD~1" dir);
  if index_size dir * 2 > before then
    Alcotest.failf "%d bytes, from %d" (index_size dir) before

let x_in_a = document "a.txt" [ occurrence "x" (0, 0, 1) ]
let delete_unused dir = with_config dir Indexes.delete_unused
let is_stored ?commit dir = stored ?commit dir <> []

let an_open_reviews_indexes_are_kept () =
  with_repo @@ fun dir ->
  sh dir "git checkout -q main";
  ignore (index_documents dir [ x_in_a ]);
  sh dir "git checkout -q feature";
  let rid = Cli_tests.request ~as_:"agent" dir in
  ignore (index_documents dir [ x_in_a ]);
  sh dir "git commit -q --allow-empty -m next";
  ignore (index_documents dir [ x_in_a ]);
  sh dir "git checkout -q --detach && git commit -q --allow-empty -m elsewhere";
  let check what expected commit =
    Alcotest.(check bool) what expected (is_stored ~commit dir)
  in
  delete_unused dir;
  check "the base" true "main";
  check "the first snapshot" true "feature~1";
  check "a head not yet a snapshot" true "feature";
  ignore (Cli_tests.ok ~as_:"you" dir [ "review"; "close"; rid; "merged" ]);
  sh dir "git checkout -q feature";
  delete_unused dir;
  check "the base of a closed review" false "main";
  check "its first snapshot" false "feature~1";
  check "what is checked out" true "feature"

let another_worktrees_index_is_kept () =
  with_repo @@ fun dir ->
  ignore (index_documents dir [ x_in_a ]);
  sh dir "git worktree add -q --detach .git/other feature";
  sh dir "git checkout -q main";
  delete_unused dir;
  Alcotest.(check bool) "kept" true (is_stored ~commit:"feature" dir);
  sh dir "git worktree remove .git/other";
  delete_unused dir;
  Alcotest.(check bool) "deleted" false (is_stored ~commit:"feature" dir)

(* Enough for two batches of 100, three of 10 and four single rows. *)
let many_rows_are_all_stored () =
  with_repo @@ fun dir ->
  let numbers = List.init 234 Fun.id in
  let name n = Format.asprintf "s%d" n in
  let symbols =
    numbers
    |> List.map @@ fun n ->
       Scip_proto.make_symbol_information ~symbol:(name n)
         ~documentation:[ Format.asprintf "About %d" n ]
         ()
  in
  let occurrences =
    numbers
    |> List.map @@ fun n -> occurrence ~role:Definition (name n) (n, n, n + 2)
  in
  ignore (index_documents dir [ document "a.txt" ~symbols occurrences ]);
  strings "occurrences"
    (numbers
    |> List.map @@ fun n ->
       Format.asprintf "a.txt %d:%d-%d d #%d" (n + 1) (n + 1) (n + 3) (n + 1))
    (stored dir);
  strings "documentation"
    (numbers |> List.map @@ fun n -> Format.asprintf "#%d About %d" (n + 1) n)
    (query dir
       Caqti.Templater.T.(unit -->* string)
       {|SELECT '#' || symbol || ' ' || documentation
FROM symbol_docs
ORDER BY symbol|})

let deleting_makes_the_file_smaller () =
  with_repo @@ fun dir ->
  let check_round what =
    ignore (index_documents dir [ many_occurrences ]);
    let before = index_size dir in
    sh dir "git commit -q --allow-empty -m next";
    delete_unused dir;
    if index_size dir * 2 > before then
      Alcotest.failf "%s: %d bytes, from %d" what (index_size dir) before
  in
  check_round "the first time";
  check_round "again"

let a_failed_run_keeps_the_index () =
  with_repo @@ fun dir ->
  let good = document "a.txt" [ occurrence "x" (0, 0, 1) ] in
  ignore (index_documents dir [ good ]);
  expect_error "invalid_scip_file" "two.scip" (fun () ->
      index_files dir
        [
          ("one.scip", scip_index (Unix.realpath dir) [ document "b.txt" [] ]);
          ("two.scip", "not protobuf");
        ]);
  strings "stored" [ "a.txt 1:1-2 r #1" ] (stored dir)

let the_command_must_be_allowed () =
  with_repo @@ fun dir ->
  expect_error "no_index_command" "index.command" (fun () -> index dir);
  write dir command_path {|[index]
	command = touch ran
|};
  let refused () =
    expect_error "index_command_not_allowed" "git nit index allow" (fun () ->
        index dir);
    Alcotest.(check bool)
      "it didn't run" false
      (Sys.file_exists (Filename.concat dir "ran"))
  in
  refused ();
  set_command ~approved:false dir "touch ran";
  refused ()

let a_failed_command_fails () =
  with_repo @@ fun dir ->
  let fails command kind text =
    set_command dir command;
    expect_error kind text (fun () -> index dir)
  in
  fails "exit 3" "index_command_failed" "exited with code 3";
  fails {|true\nexit 4|} "index_command_failed" "exited with code 4";
  fails "kill -TERM $$" "index_command_failed" "was killed by";
  fails "true" "no_scip_files" "wrote no `.scip` files to `$SCIP_OUTDIR`"

let the_commit_must_be_what_is_indexed () =
  with_repo @@ fun dir ->
  let fails command kind =
    set_command dir command;
    expect_error kind "" (fun () -> index dir)
  in
  let file = Filename.concat dir ".git/empty.scip" in
  Out_channel.with_open_bin file (fun channel ->
      output_string channel (scip_index (Unix.realpath dir) []));
  let copy = Format.asprintf "cp %s $SCIP_OUTDIR" file in
  fails (Format.asprintf "%s; echo x >> a.txt" copy) "changed_while_indexing";
  fails copy "uncommitted_changes";
  sh dir "git add a.txt";
  fails copy "uncommitted_changes";
  sh dir "git reset -q --hard";
  fails
    (Format.asprintf
       "%s; git -c user.name=t -c user.email=t@t commit -q --allow-empty -m x"
       copy)
    "changed_while_indexing"

(* Sets a server's repository a command that writes an index of a.txt. *)
let set_server_command (s : Server_tests.server) =
  let file = Filename.concat s.dir ".git/one.scip" in
  Out_channel.with_open_bin file (fun channel ->
      output_string channel
        (scip_index (Unix.realpath s.dir)
           [
             document "a.txt"
               ~symbols:
                 [
                   Scip_proto.make_symbol_information ~symbol:"x"
                     ~signature_documentation:
                       (Scip_proto.make_signature ~language:"text"
                          ~text:"x : int" ())
                     ();
                 ]
               [
                 occurrence ~role:Definition "x" (0, 0, 3);
                 occurrence "x" (1, 0, 3);
               ];
           ]));
  write s.dir command_path
    (Format.asprintf {|[index]
	command = cp %s $SCIP_OUTDIR
|} file)

let answer_and_index session =
  ignore (Indexes.approve_command session ~approved:true);
  ignore
    (Indexes.run session
       (Indexes.require_command session)
       ~log:(Eio.Flow.buffer_sink (Buffer.create 64)))

let the_web_api_answers () =
  Server_tests.with_server @@ fun s ->
  let open Server_tests in
  let at ?(query = "path=a.txt&line=1&character=2") question =
    Format.asprintf "/api/commits/%s/%s?%s" (rev s "feature") question query
  in
  let names path =
    Format.asprintf "/api/commits/%s/names/%s" (rev s "feature") path
  in
  fails 404 "commit_not_indexed" (s.call `GET (at "definition"));
  fails 404 "commit_not_indexed" (s.call `GET (names "a.txt"));
  fails 404 "commit_not_indexed" (s.call `GET (at "hover"));
  let order =
    Format.asprintf "/api/diff/order?from=%s&to=%s" (rev s "main")
      (rev s "feature")
  in
  fails 404 "commit_not_indexed" (s.call `GET order);
  set_server_command s;
  s.as_ you answer_and_index;
  Alcotest.check string "order" {|["a.txt"]|} (get s order);
  let answer = get s (names "a.txt") in
  let { indexed_at; names = known } = Api_j.file_names_of_string answer in
  let symbol =
    match known with
    | { range = _; symbols = [ symbol ] } :: _ -> symbol
    | _ -> Alcotest.fail "expected a name of one symbol"
  in
  Alcotest.check string "names"
    (Format.asprintf
       {|{"indexed_at":"%a","names":[{"range":{"start":{"line":1,"character":1},"end":{"line":1,"character":4}},"symbols":[%a]},{"range":{"start":{"line":2,"character":1},"end":{"line":2,"character":4}},"symbols":[%a]}]}|}
       Time.pp indexed_at Symbol_id.pp symbol Symbol_id.pp symbol)
    answer;
  Alcotest.check string "a file without names"
    (Format.asprintf {|{"indexed_at":"%a","names":[]}|} Time.pp indexed_at)
    (get s (names "b.txt"));
  let location line =
    Format.asprintf
      {|[{"path":"a.txt","range":{"start":{"line":%d,"character":1},"end":{"line":%d,"character":4}}}]|}
      line line
  in
  Alcotest.check string "definition" (location 1) (get s (at "definition"));
  Alcotest.check string "references" (location 2) (get s (at "references"));
  Alcotest.check string "declaration" "[]" (get s (at "declaration"));
  Alcotest.check string "implementation" "[]" (get s (at "implementation"));
  Alcotest.check string "hover"
    {|[{"signature":{"language":"text","text":"x : int"}}]|}
    (get s (at "hover"));
  let missing = at ~query:"path=none.txt&line=1&character=1" in
  fails 404 "file_not_found" (s.call `GET (missing "definition"));
  fails 404 "file_not_found" (s.call `GET (missing "hover"));
  fails 404 "file_not_found" (s.call `GET (names "none.txt"));
  fails 400 "missing_query"
    (s.call `GET (at ~query:"path=a.txt&line=1" "hover"));
  fails 404 "no_route" (s.call `GET (at "rename"));
  fails 400 "missing_query"
    (s.call `GET (at ~query:"path=a.txt&line=1" "definition"));
  fails 400 "invalid_query"
    (s.call `GET (at ~query:"path=a.txt&line=0&character=1" "definition"));
  fails 400 "invalid_query"
    (s.call `GET (at ~query:"path=a.txt&line=1&character=0" "definition"))

let reading_order ?(to_ = "HEAD") dir =
  let oid rev = Oid.of_string (git_out dir [ "rev-parse"; rev ]) in
  with_config dir @@ fun session ->
  List.map Path.to_string
    (Indexes.reading_order session ~from:(oid "main") ~to_:(oid to_))

let changed_files_are_ordered_by_what_they_use () =
  with_repo @@ fun dir ->
  sh dir
    "echo c > c.txt && echo d > d.txt && echo e > e.txt && git rm -q b.txt && \
     git add -A && git commit -q -m more";
  ignore
    (index_documents dir
       [
         document "a.txt"
           [
             occurrence ~role:Definition "own" (0, 0, 3);
             occurrence "own" (1, 0, 3);
             occurrence "defined" (2, 0, 3);
             occurrence "library" (2, 3, 4);
           ];
         document "c.txt" [ occurrence "declared" (0, 0, 1) ];
         document "d.txt" [ occurrence ~role:Declaration "declared" (0, 0, 1) ];
         document "e.txt" [ occurrence ~role:Definition "defined" (0, 0, 1) ];
       ]);
  strings "definitions and declarations first, a deleted file by path"
    [ "e.txt"; "a.txt"; "b.txt"; "d.txt"; "c.txt" ]
    (reading_order dir);
  match reading_order ~to_:"HEAD~1" dir with
  | _ -> Alcotest.fail "expected commit_not_indexed"
  | exception Error.Error e ->
      Alcotest.(check string) "error" "commit_not_indexed" (Error.kind e)

let the_cli_deletes_unused_indexes () =
  with_repo @@ fun dir ->
  ignore (index_documents dir [ x_in_a ]);
  sh dir "git commit -q --allow-empty -m next";
  ignore (Cli_tests.ok ~as_:"you" dir [ "index"; "run" ]);
  Alcotest.(check bool) "the one before" false (is_stored ~commit:"HEAD~1" dir)

let the_cli_prints_errors () =
  with_repo @@ fun dir ->
  ignore (index_with_errors dir : Indexes.indexed);
  let run format =
    Cli_tests.ok ~as_:"you" dir [ "index"; "run"; "-o"; format ] |> String.trim
  in
  Alcotest.(check string)
    "JSON"
    {|{"files":2,"files_with_errors":1,"first":{"path":"b.txt","message":"broken"}}|}
    (field "errors" (json_object (run "json")));
  let text = run "text" in
  if
    not
      (Str_contains.contains text
         "errors in 1 of 2 files, first in b.txt: broken")
  then Alcotest.failf "expected the errors in %s" text

let the_cli_indexes () =
  with_repo @@ fun dir ->
  let file = Filename.concat dir ".git/one.scip" in
  Out_channel.with_open_bin file (fun channel ->
      output_string channel
        (scip_index (Unix.realpath dir)
           [ document "a.txt" [ occurrence "x" (0, 0, 1) ] ]));
  write dir command_path
    (Format.asprintf {|[index]
	command = cp %s $SCIP_OUTDIR
|} file);
  ignore (Cli_tests.ok ~as_:"you" dir [ "index"; "allow" ]);
  Alcotest.(check string)
    "printed"
    (Format.asprintf {|{"commit":"%s","files":1,"occurrences":1}|}
       (git_out dir [ "rev-parse"; "HEAD" ]))
    (String.trim (Cli_tests.ok ~as_:"you" dir [ "index"; "run" ]))

let the_cli_answers () =
  with_repo @@ fun dir ->
  let ask ?(flags = []) question at =
    String.trim
      (Cli_tests.ok ~as_:"you" dir ([ "index"; question; at ] @ flags))
  in
  let failure =
    Cli_tests.failure ~as_:"you" dir [ "index"; "hover"; "a.txt:1:1" ]
  in
  Alcotest.(check string)
    "not indexed" {|"commit_not_indexed"|} (field "error" failure);
  let x =
    Scip_proto.make_symbol_information ~symbol:"x"
      ~signature_documentation:
        (Scip_proto.make_signature ~language:"text" ~text:"x : int" ())
      ~documentation:[ "Counts." ] ()
  in
  let y =
    Scip_proto.make_symbol_information ~symbol:"y"
      ~relationships:
        [ Scip_proto.make_relationship ~symbol:"x" ~is_implementation:true () ]
      ()
  in
  ignore
    (index_documents dir
       [
         document "a.txt" ~symbols:[ x; y ]
           [
             occurrence ~role:Definition "x" (0, 0, 3);
             occurrence "x" (1, 0, 3);
             occurrence ~role:Definition "y" (2, 0, 3);
           ];
         document "b.txt"
           [
             occurrence ~role:Declaration "x" (0, 1, 3); occurrence "x" (1, 0, 1);
           ];
       ]);
  let json what expected question at =
    Alcotest.(check string) what expected (ask question at)
  in
  json "definition"
    {|[{"path":"a.txt","range":{"start":{"line":1,"character":1},"end":{"line":1,"character":4}}}]|}
    "definition" "a.txt:2:3";
  json "hover"
    {|[{"signature":{"language":"text","text":"x : int"},"documentation":"Counts."}]|}
    "hover" "a.txt:2:3";
  List.iter
    (fun question ->
      let failure =
        Cli_tests.failure ~as_:"you" dir [ "index"; question; "none.txt:1:1" ]
      in
      Alcotest.(check string)
        question {|"file_not_found"|} (field "error" failure))
    [ "definition"; "hover" ];
  json "nothing there" "[]" "definition" "a.txt:2:4";
  let text what expected question at =
    Alcotest.(check string)
      what expected
      (ask ~flags:[ "-o"; "text" ] question at)
  in
  text "definition as text" "a.txt:1:1" "definition" "b.txt:2:1";
  text "declaration as text" "b.txt:1:2" "declaration" "a.txt:1:1";
  text "references as text" {|a.txt:2:1
b.txt:2:1|} "references" "a.txt:1:1";
  text "implementation as text" "a.txt:3:1" "implementation" "a.txt:1:1";
  text "hover as text" {|x : int

Counts.|} "hover" "a.txt:1:1";
  text "no place" "Nothing found." "references" "a.txt:3:1";
  text "no docs" "Nothing found." "hover" "a.txt:3:1";
  List.iter
    (fun place ->
      let ({ code; out } : Cli_tests.result) =
        Cli_tests.cli ~as_:"you" dir [ "index"; "definition"; place ]
      in
      Alcotest.(check int) place 124 code;
      if not (Str_contains.contains out "is not a position in a file") then
        Alcotest.failf "%s: unexpected %s" place out)
    [ "a.txt"; "a.txt:1"; ":1:1"; "a.txt:0:1"; "a.txt:1:0"; "a.txt:one:1" ]

let the_cli_counts_columns_as_told () =
  with_repo @@ fun dir ->
  write dir "a.txt" "é𝒳z\n";
  sh dir "git commit -q -am accents";
  let index_with others =
    ignore
      (index_documents dir
         [
           document "a.txt" (occurrence ~role:Definition "z" (0, 3, 4) :: others);
         ])
  in
  index_with [];
  let args question encoding at =
    [ "index"; question; at; "--position-encoding"; encoding ]
  in
  let ask question encoding at =
    String.trim (Cli_tests.ok ~as_:"you" dir (args question encoding at))
  in
  let z encoding column =
    Alcotest.(check string)
      encoding
      (Format.asprintf
         {|[{"path":"a.txt","range":{"start":{"line":1,"character":%d},"end":{"line":1,"character":%d}}}]|}
         column (column + 1))
      (ask "definition" encoding (Format.asprintf "a.txt:1:%d" column))
  in
  z "utf-8" 7;
  z "utf-16" 4;
  z "utf-32" 3;
  let nothing what at =
    Alcotest.(check string) what "[]" (ask "definition" "utf-8" at)
  in
  nothing "inside a character" "a.txt:1:2";
  nothing "after the line" "a.txt:1:9";
  nothing "after the file" "a.txt:2:1";
  Alcotest.(check string) "hover" "[]" (ask "hover" "utf-8" "a.txt:1:7");
  index_with [ occurrence "z" (0, 50, 51) ];
  let failure =
    Cli_tests.failure ~as_:"you" dir (args "references" "utf-8" "a.txt:1:7")
  in
  Alcotest.(check string)
    "a name the file doesn't have" {|"name_outside_file"|}
    (field "error" failure);
  Alcotest.(check int)
    "an unknown encoding" 124
    (Cli_tests.cli ~as_:"you" dir (args "hover" "utf-7" "a.txt:1:1")).code

let a_path_can_hold_colons () =
  with_repo @@ fun dir ->
  sh dir "echo x > a:1.txt && git add -A && git commit -q -m colon";
  ignore
    (index_documents dir
       [ document "a:1.txt" [ occurrence ~role:Definition "x" (0, 0, 1) ] ]);
  Alcotest.(check string)
    "found" "a:1.txt:1:1"
    (String.trim
       (Cli_tests.ok ~as_:"you" dir
          [ "index"; "definition"; "a:1.txt:1:1"; "-o"; "text" ]))

let tests =
  [
    case "it stores what indexers write" it_stores_what_indexers_write;
    case "errors are counted and replaced" errors_are_counted_and_replaced;
    case "paths are from the repository" paths_are_from_the_repository;
    case "a SCIP file without a root is refused"
      a_scip_file_without_a_root_is_refused;
    case "positions are in UTF-16" positions_are_in_utf16;
    case "a byte that isn't UTF-8 counts as one"
      a_byte_that_isn't_utf8_counts_as_one;
    case "old ranges are read" old_ranges_are_read;
    case "a name over several lines is left out"
      a_name_over_several_lines_is_left_out;
    case "relationships are stored" relationships_are_stored;
    case "each commit has its latest index" each_commit_has_its_latest_index;
    case "it reads a real indexer" it_reads_a_real_indexer;
    case "the four questions" the_four_questions;
    case "which symbol is at a position" which_symbol_is_at_a_position;
    case "a definition may be elsewhere" a_definition_may_be_elsewhere;
    case "what a symbol is" what_a_symbol_is;
    case "names are what has an answer" names_are_what_has_an_answer;
    case "names share symbols" names_share_symbols;
    case "only an indexed commit answers" only_an_indexed_commit_answers;
    case "an invalid file fails" an_invalid_file_fails;
    case "opening doesn't wait for a write" opening_doesn't_wait_for_a_write;
    case "a new database can be opened at once"
      a_new_database_can_be_opened_at_once;
    case "opening a new database waits for a lock"
      opening_a_new_database_waits_for_a_lock;
    case "another schema is replaced" another_schema_is_replaced;
    case "a failed run keeps the index" a_failed_run_keeps_the_index;
    case "an open review's indexes are kept" an_open_reviews_indexes_are_kept;
    case "another worktree's index is kept" another_worktrees_index_is_kept;
    case "many rows are all stored" many_rows_are_all_stored;
    case "deleting makes the file smaller" deleting_makes_the_file_smaller;
    case "the CLI deletes unused indexes" the_cli_deletes_unused_indexes;
    case "the command must be allowed" the_command_must_be_allowed;
    case "a failed command fails" a_failed_command_fails;
    case "the commit must be what is indexed" the_commit_must_be_what_is_indexed;
    case "the web API answers" the_web_api_answers;
    case "changed files are ordered by what they use"
      changed_files_are_ordered_by_what_they_use;
    case "the CLI indexes" the_cli_indexes;
    case "the CLI prints errors" the_cli_prints_errors;
    case "the CLI answers" the_cli_answers;
    case "the CLI counts columns as told" the_cli_counts_columns_as_told;
    case "a path can hold colons" a_path_can_hold_colons;
  ]
