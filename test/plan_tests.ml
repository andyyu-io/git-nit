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

let every_query_uses_an_index () =
  let dir = Filename.temp_dir "git-nit-plans" "" in
  Fun.protect
    ~finally:(fun () ->
      ignore (Sys.command (Format.asprintf "rm -rf %s" (Filename.quote dir))))
    (fun () ->
      Eio_main.run (fun stdenv ->
          Eio.Switch.run @@ fun sw ->
          let store =
            Store.open_ ~sw
              ~stdenv:(stdenv :> Caqti_eio.stdenv)
              (Filename.concat dir "plans.db")
              Frozen
          in
          let plans = Store.query_plans store in
          Store.close store;
          let bad =
            List.concat_map
              (fun (p : Store.plan) ->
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
              (fun (p : Store.plan) ->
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
