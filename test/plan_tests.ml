open Navigation
open Storage

(* Reads that must see every row: the whole migration log, in order, every
   author, by the name the table is keyed by, and SQLite's own catalog, which
   has no indexes. *)
let whole_table_reads =
  [ "SCAN migration_log"; "SCAN sqlite_schema"; "SCAN authors" ]

let bad_step step =
  let scans_table =
    String.starts_with ~prefix:"SCAN " step
    && (not (Str_contains.contains step " USING "))
    && (not (Str_contains.contains step " VIRTUAL TABLE "))
    && not (List.mem step whole_table_reads)
  in
  scans_table || Str_contains.contains step "TEMP B-TREE"

(* Both databases' tables on one connection, which finds a table in whichever
   has it, as the statements are recorded together. *)
let open_both ~sw ~stdenv dir =
  let reviews = Filename.concat dir "reviews.db" in
  let indexes = Filename.concat dir "indexes.db" in
  Store.close (Store.open_ ~sw ~stdenv reviews Frozen);
  Index_store.close (Index_store.open_ ~sw ~stdenv indexes);
  let db = Db.open_ ~sw ~stdenv reviews in
  Db.read db (fun tx ->
      Db.exec_script tx (Format.asprintf "ATTACH '%s' AS indexes" indexes));
  db

type plan = { sql : string; steps : string list }

let every_query_uses_an_index () =
  let dir = Filename.temp_dir "git-nit-plans" "" in
  Fun.protect
    ~finally:(fun () ->
      ignore (Sys.command (Format.asprintf "rm -rf %s" (Filename.quote dir))))
    (fun () ->
      Eio_main.run (fun stdenv ->
          Eio.Switch.run @@ fun sw ->
          let db = open_both ~sw ~stdenv:(stdenv :> Caqti_eio.stdenv) dir in
          let plans =
            Db.read db (fun tx ->
                List.map
                  (fun sql ->
                    { sql = Db.Sql.text sql; steps = Db.query_plan tx sql })
                  (Db.Sql.all ()))
          in
          Db.close db;
          let bad =
            List.concat_map
              (fun (p : plan) ->
                List.filter_map
                  (fun step ->
                    if bad_step step then
                      Some (Format.asprintf "%s: %s" step p.sql)
                    else None)
                  p.steps)
              plans
          in
          Alcotest.(check bool)
            "some queries were checked" true
            (List.length plans > 20);
          (* An INSERT of VALUES has nothing to plan; any other statement
             without one would mean the test checks nothing. *)
          let unplanned =
            List.filter_map
              (fun (p : plan) ->
                let insert = String.starts_with ~prefix:"INSERT INTO" p.sql in
                if p.steps = [] && not insert then Some p.sql else None)
              plans
          in
          Alcotest.(check (list string))
            "statements without a plan" [] unplanned;
          Alcotest.(check (list string)) "scans and sorts" [] bad))

let tests =
  [
    Alcotest.test_case "every query uses an index" `Quick
      every_query_uses_an_index;
  ]
