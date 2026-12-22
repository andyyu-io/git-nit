open Model
open Navigation
open Review
open Storage
open Types
open Fixtures

(* [git nit index], with SCIP files as indexers write them. *)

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
  write dir Index_command.file
    (Format.asprintf {|[index]
	command = "%s"
|} command);
  ignore (with_config dir (fun env -> Core.approve_index_command env ~approved))

let index dir =
  with_config dir (fun env ->
      Core.index env ~log:(Eio.Flow.buffer_sink (Buffer.create 64)))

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

let query dir typ sql =
  Eio_main.run @@ fun stdenv ->
  Eio.Switch.run @@ fun sw ->
  let path = Index_store.path ~common_dir:(Filename.concat dir ".git") in
  let module Connection =
    (val Caqti_eio.or_fail
           (Caqti_eio_unix.connect ~sw
              ~stdenv:(stdenv :> Caqti_eio.stdenv)
              (Uri.make ~scheme:"sqlite3" ~path ())))
  in
  Caqti_eio.or_fail
    (Connection.collect_list (Caqti.Templater.static typ sql) ())

(* Every occurrence stored for a commit, by default the one checked out, with
   which symbol it is of: symbols are told apart, not only named. *)
let stored ?(commit = "HEAD") dir =
  List.map
    (fun (path, (line, start, end_), role, symbol) ->
      Format.asprintf "%s %d:%d-%d %s %s" path line start end_ role symbol)
    (query dir
       Caqti.Templater.T.(unit -->* t4 string (t3 int int int) string string)
       (Format.asprintf
          {|SELECT documents.path, start_line, start_character, end_character, role,
  symbols.name || '#' || (SELECT count(*) FROM symbols AS earlier
    WHERE earlier.code_index = symbols.code_index AND earlier.id <= symbols.id)
FROM occurrences
JOIN documents ON documents.id = occurrences.document
JOIN symbols ON symbols.id = occurrences.symbol
JOIN code_indexes ON code_indexes.id = documents.code_index
WHERE commit_oid = '%s'
ORDER BY documents.path, documents.id, start_line, start_character|}
          (git_out dir [ "rev-parse"; commit ])))

let strings = Alcotest.(check (list string))

let expect_error kind text f =
  match f () with
  | (_ : Core.indexed) -> Alcotest.failf "expected %s" kind
  | exception Error.Error e ->
      Alcotest.(check string) "error" kind (Error.kind e);
      if not (Str_contains.contains (Error.message e) text) then
        Alcotest.failf "expected %S in %s" text (Error.message e);
      ignore (Error.json e)

let it_stores_what_indexers_write () =
  with_repo (fun dir ->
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
              scip_index web
                [ document "b.txt" [ occurrence "shared" (0, 0, 3) ] ] );
            ("notes.txt", "not an index");
          ]
      in
      Alcotest.(check int) "files" 2 indexed.files;
      Alcotest.(check int) "occurrences" 5 indexed.occurrences;
      strings "stored"
        [
          "a.txt 0:0-3 definition shared#1";
          "a.txt 1:0-3 declaration shared#1";
          "a.txt 2:0-5 reference local 1#2";
          "b.txt 0:1-2 reference local 1#3";
          "b.txt 0:0-3 reference shared#1";
        ]
        (stored dir))

let paths_are_from_the_repository () =
  with_repo (fun dir ->
      sh dir
        "mkdir 'a web' && echo x > 'a web/c.txt' && git add -A && git commit \
         -q -m web";
      let root = Filename.concat (Unix.realpath dir) "a%20web" in
      ignore
        (index_files dir
           [
             ( "web.scip",
               scip_index root [ document "c.txt" [ occurrence "c" (0, 0, 1) ] ]
             );
           ]);
      strings "stored" [ "a web/c.txt 0:0-1 reference c#1" ] (stored dir))

let positions_are_in_utf16 () =
  with_repo (fun dir ->
      write dir "a.txt" {|é𝒳z
|};
      sh dir "git commit -q -am accents";
      let z encoding start =
        ignore
          (index_documents dir
             [
               document ~encoding "a.txt"
                 [ occurrence "z" (0, start, start + 1) ];
             ]);
        strings "stored" [ "a.txt 0:3-4 reference z#1" ] (stored dir)
      in
      z Utf8_code_unit_offset_from_line_start 6;
      z Utf16_code_unit_offset_from_line_start 3;
      z Utf32_code_unit_offset_from_line_start 2)

let a_byte_that_isn't_utf8_counts_as_one () =
  with_repo (fun dir ->
      write dir "a.txt" "caf\xe9 z\n";
      sh dir "git commit -q -am latin1";
      ignore
        (index_documents dir
           [
             document ~encoding:Utf8_code_unit_offset_from_line_start "a.txt"
               [ occurrence "z" (0, 5, 6) ];
           ]);
      strings "stored" [ "a.txt 0:5-6 reference z#1" ] (stored dir))

let old_ranges_are_read () =
  with_repo (fun dir ->
      let old range =
        Scip_proto.make_occurrence ~symbol:"x"
          ~range:(List.map Int32.of_int range)
          ()
      in
      ignore
        (index_documents dir
           [ document "a.txt" [ old [ 0; 1; 2 ]; old [ 1; 0; 2; 3 ] ] ]);
      strings "stored"
        [ "a.txt 0:1-2 reference x#1"; "a.txt 1:0-3 reference x#1" ]
        (stored dir))

let relationships_are_stored () =
  with_repo (fun dir ->
      let dog =
        Scip_proto.make_symbol_information ~symbol:"dog"
          ~relationships:
            [
              Scip_proto.make_relationship ~symbol:"animal"
                ~is_implementation:true ~is_reference:true ();
              Scip_proto.make_relationship ~symbol:"kind"
                ~is_type_definition:true ();
              Scip_proto.make_relationship ~symbol:"mixin" ~is_definition:true
                ();
            ]
          ()
      in
      let documents = [ document ~symbols:[ dog ] "a.txt" [] ] in
      let file = scip_index (Unix.realpath dir) documents in
      ignore (index_files dir [ ("one.scip", file); ("two.scip", file) ]);
      strings "relationships"
        [
          "dog defined_by mixin";
          "dog has_type kind";
          "dog implements animal";
          "dog referenced_with animal";
        ]
        (query dir
           Caqti.Templater.T.(unit -->* string)
           {|SELECT symbols.name || ' ' || relation || ' ' || others.name
FROM relationships
JOIN symbols ON symbols.id = relationships.symbol
JOIN symbols AS others ON others.id = relationships.other
ORDER BY relation|}))

let each_commit_has_its_latest_index () =
  with_repo (fun dir ->
      let index_x start =
        ignore
          (index_documents dir
             [ document "a.txt" [ occurrence "x" (0, start, start + 1) ] ])
      in
      index_x 0;
      index_x 1;
      strings "replaced" [ "a.txt 0:1-2 reference x#1" ] (stored dir);
      sh dir "git commit -q --allow-empty -m next";
      index_x 2;
      strings "this commit" [ "a.txt 0:2-3 reference x#1" ] (stored dir);
      strings "the one before"
        [ "a.txt 0:1-2 reference x#1" ]
        (stored ~commit:"HEAD~1" dir))

let it_reads_a_real_indexer () =
  Lsp_index_tests.with_built_project (fun dir ->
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
           (String.starts_with ~prefix:"caller.ml 3:31-36 reference ")
           (stored dir)))

let an_invalid_file_fails () =
  with_repo (fun dir ->
      let check text documents =
        expect_error "invalid_scip_file" text (fun () ->
            index_documents dir documents)
      in
      check "doesn't say what positions in a.txt count"
        [
          document ~encoding:Unspecified_position_encoding "a.txt"
            [ occurrence "x" (0, 0, 1) ];
        ];
      check "has a malformed range in a.txt"
        [ document "a.txt" [ Scip_proto.make_occurrence ~symbol:"x" () ] ];
      let utf8 = Scip_proto.Utf8_code_unit_offset_from_line_start in
      check "line 100 of a.txt"
        [ document ~encoding:utf8 "a.txt" [ occurrence "x" (99, 0, 1) ] ];
      check "line 1 of a.txt"
        [ document ~encoding:utf8 "a.txt" [ occurrence "x" (0, 0, 99) ] ];
      expect_error "invalid_scip_file" "isn't a SCIP index" (fun () ->
          index_files dir [ ("one.scip", "not protobuf") ]);
      expect_error "invalid_scip_file" "isn't in the repository" (fun () ->
          index_files dir [ ("one.scip", scip_index "/" []) ]);
      expect_error "invalid_scip_file" "isn't in the repository" (fun () ->
          index_files dir [ ("one.scip", scip_index "/nowhere/at/all" []) ]))

let opening_doesn't_wait_for_a_write () =
  with_repo (fun dir ->
      ignore (index_documents dir []);
      Eio_main.run @@ fun stdenv ->
      Eio.Switch.run @@ fun sw ->
      let stdenv' = (stdenv :> Caqti_eio.stdenv) in
      let path = Index_store.path ~common_dir:(Filename.concat dir ".git") in
      let writer = Db.open_ ~sw ~stdenv:stdenv' path in
      Db.write writer (fun (_ : Db.tx) ->
          Eio.Time.with_timeout_exn (Eio.Stdenv.clock stdenv) 2.0 (fun () ->
              Index_store.close (Index_store.open_ ~sw ~stdenv:stdenv' path)));
      Db.close writer)

let a_new_database_can_be_opened_at_once () =
  with_repo (fun dir ->
      Eio_main.run @@ fun stdenv ->
      Eio.Switch.run @@ fun sw ->
      let stdenv = (stdenv :> Caqti_eio.stdenv) in
      List.iter
        (fun round ->
          let path =
            Filename.concat dir (Format.asprintf ".git/new-%d.db" round)
          in
          Eio.Fiber.List.iter
            (fun (_ : int) ->
              Index_store.close (Index_store.open_ ~sw ~stdenv path))
            (List.init 16 Fun.id))
        (List.init 100 Fun.id))

let another_schema_is_replaced () =
  with_repo (fun dir ->
      let x = document "a.txt" [ occurrence "x" (0, 0, 1) ] in
      ignore (index_documents dir [ x ]);
      Eio_main.run (fun stdenv ->
          Eio.Switch.run @@ fun sw ->
          let db =
            Db.open_ ~sw
              ~stdenv:(stdenv :> Caqti_eio.stdenv)
              (Index_store.path ~common_dir:(Filename.concat dir ".git"))
          in
          Db.write db (fun tx ->
              Db.exec_script tx
                "ALTER TABLE documents RENAME COLUMN path TO file";
              Db.set_user_version tx 1);
          Db.close db);
      sh dir "git commit -q --allow-empty -m next";
      ignore (index_documents dir [ x ]);
      strings "this commit" [ "a.txt 0:0-1 reference x#1" ] (stored dir);
      strings "the one before" [] (stored ~commit:"HEAD~1" dir))

let a_failed_run_keeps_the_index () =
  with_repo (fun dir ->
      let good = document "a.txt" [ occurrence "x" (0, 0, 1) ] in
      ignore (index_documents dir [ good ]);
      expect_error "invalid_scip_file" "two.scip" (fun () ->
          index_files dir
            [
              ( "one.scip",
                scip_index (Unix.realpath dir) [ document "b.txt" [] ] );
              ("two.scip", "not protobuf");
            ]);
      strings "stored" [ "a.txt 0:0-1 reference x#1" ] (stored dir))

let the_command_must_be_allowed () =
  with_repo (fun dir ->
      expect_error "no_index_command" "index.command" (fun () -> index dir);
      write dir Index_command.file {|[index]
	command = touch ran
|};
      let refused () =
        expect_error "index_command_not_allowed" "git nit allow" (fun () ->
            index dir);
        Alcotest.(check bool)
          "it didn't run" false
          (Sys.file_exists (Filename.concat dir "ran"))
      in
      refused ();
      set_command ~approved:false dir "touch ran";
      refused ())

let a_failed_command_fails () =
  with_repo (fun dir ->
      let fails command kind text =
        set_command dir command;
        expect_error kind text (fun () -> index dir)
      in
      fails "exit 3" "index_command_failed" "exited with code 3";
      fails "kill -TERM $$" "index_command_failed" "was killed by";
      fails "true" "no_scip_files" "wrote no .scip files to $SCIP_OUTDIR")

let the_commit_must_be_what_is_indexed () =
  with_repo (fun dir ->
      let fails command kind =
        set_command dir command;
        expect_error kind "" (fun () -> index dir)
      in
      let file = Filename.concat dir ".git/empty.scip" in
      Out_channel.with_open_bin file (fun channel ->
          output_string channel (scip_index (Unix.realpath dir) []));
      let copy = Format.asprintf "cp %s $SCIP_OUTDIR" file in
      fails
        (Format.asprintf "%s; echo x >> a.txt" copy)
        "changed_while_indexing";
      fails copy "uncommitted_changes";
      sh dir "git add a.txt";
      fails copy "uncommitted_changes";
      sh dir "git reset -q --hard";
      fails
        (Format.asprintf
           "%s; git -c user.name=t -c user.email=t@t commit -q --allow-empty \
            -m x"
           copy)
        "changed_while_indexing")

let the_cli_indexes () =
  with_repo (fun dir ->
      let file = Filename.concat dir ".git/one.scip" in
      Out_channel.with_open_bin file (fun channel ->
          output_string channel
            (scip_index (Unix.realpath dir)
               [ document "a.txt" [ occurrence "x" (0, 0, 1) ] ]));
      write dir Index_command.file
        (Format.asprintf {|[index]
	command = cp %s $SCIP_OUTDIR
|} file);
      ignore (Cli_tests.ok ~as_:"you" dir [ "allow" ]);
      Alcotest.(check string)
        "printed"
        (Format.asprintf {|{"commit":"%s","files":1,"occurrences":1}|}
           (git_out dir [ "rev-parse"; "HEAD" ]))
        (String.trim (Cli_tests.ok ~as_:"you" dir [ "index" ])))

let tests =
  let case name f = Alcotest.test_case name `Quick f in
  [
    case "it stores what indexers write" it_stores_what_indexers_write;
    case "paths are from the repository" paths_are_from_the_repository;
    case "positions are in UTF-16" positions_are_in_utf16;
    case "a byte that isn't UTF-8 counts as one"
      a_byte_that_isn't_utf8_counts_as_one;
    case "old ranges are read" old_ranges_are_read;
    case "relationships are stored" relationships_are_stored;
    case "each commit has its latest index" each_commit_has_its_latest_index;
    case "it reads a real indexer" it_reads_a_real_indexer;
    case "an invalid file fails" an_invalid_file_fails;
    case "opening doesn't wait for a write" opening_doesn't_wait_for_a_write;
    case "a new database can be opened at once"
      a_new_database_can_be_opened_at_once;
    case "another schema is replaced" another_schema_is_replaced;
    case "a failed run keeps the index" a_failed_run_keeps_the_index;
    case "the command must be allowed" the_command_must_be_allowed;
    case "a failed command fails" a_failed_command_fails;
    case "the commit must be what is indexed" the_commit_must_be_what_is_indexed;
    case "the CLI indexes" the_cli_indexes;
  ]
