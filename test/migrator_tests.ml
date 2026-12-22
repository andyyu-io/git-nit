open Model
open Storage
open Migrator

let m1 =
  {
    version = 1;
    name = "one";
    up = "CREATE TABLE one (id TEXT)";
    down = "DROP TABLE one";
  }

let m2 =
  {
    version = 2;
    name = "two";
    up = "CREATE TABLE two (id TEXT)";
    down = "DROP TABLE two";
  }

let migrations = [ m1; m2 ]
let seq = ref 0

let entry ?checksum:sum ?name ?(down = `Stored) version direction : entry =
  let m = List.nth migrations (version - 1) in
  incr seq;
  {
    seq = !seq;
    version;
    name = Option.value name ~default:m.name;
    direction;
    checksum =
      Option.value sum
        ~default:(checksum (match direction with Up -> m.up | Down -> m.down));
    down =
      (match (direction, down) with
      | Up, `Stored -> Some m.down
      | Up, `Given d -> d
      | Down, (`Stored | `Given _) -> None);
    applied_at = Ids.Time.now ();
  }

let seqs = List.map (fun (e : entry) -> e.seq)
let messages = List.map Schema_problem.message
let strings = Alcotest.(list string)
let ints = Alcotest.(list int)

let ok_or_fail = function
  | Ok x -> x
  | Error p ->
      Alcotest.failf "unexpected problem: %s" (Schema_problem.message p)

let error_of = function
  | Ok _ -> Alcotest.fail "expected a problem"
  | Error p -> Schema_problem.message p

let a_checksum_is_of_the_exact_sql () =
  Alcotest.(check bool)
    "trailing space matters" false
    (String.equal (checksum "DROP TABLE one") (checksum "DROP TABLE one "))

let replaying_leaves_the_ups_not_reverted () =
  Alcotest.check ints "empty" [] (seqs (ok_or_fail (applied [])));
  let log = [ entry 1 Up; entry 2 Up; entry 2 Down; entry 2 Up ] in
  Alcotest.check ints "kept"
    [ (List.nth log 0).seq; (List.nth log 3).seq ]
    (seqs (ok_or_fail (applied log)));
  Alcotest.check ints "all reverted" []
    (seqs (ok_or_fail (applied [ entry 1 Up; entry 1 Down ])))

let a_log_out_of_order_is_refused () =
  let e = entry 2 Up in
  Alcotest.check Alcotest.string "skips"
    (Format.asprintf "log entry %d applies version 2 on top of version 0" e.seq)
    (error_of (applied [ e ]));
  let up = entry 1 Up in
  let again = entry 1 Up in
  Alcotest.check Alcotest.string "twice"
    (Format.asprintf "log entry %d applies version 1 on top of version 1"
       again.seq)
    (error_of (applied [ up; again ]));
  let a = entry 1 Up in
  let b = entry 2 Up in
  let c = entry 1 Down in
  Alcotest.check Alcotest.string "reverts below the top"
    (Format.asprintf "log entry %d reverts version 1 but version 2 is current"
       c.seq)
    (error_of (applied [ a; b; c ]));
  let d = entry 1 Down in
  Alcotest.check Alcotest.string "reverts nothing"
    (Format.asprintf "log entry %d reverts version 1 but version 0 is current"
       d.seq)
    (error_of (applied [ d ]))

let applied_migrations_must_match_the_code () =
  Alcotest.check strings "fine" []
    (messages (problems [ entry 1 Up; entry 2 Up ] migrations));
  Alcotest.check strings "edited"
    [ "version 1 (`one`) was edited after it was applied" ]
    (messages (problems [ entry ~checksum:"edited" 1 Up ] migrations));
  Alcotest.check strings "renamed"
    [ "version 1 was applied as `uno` but is `one` in the code" ]
    (messages (problems [ entry ~name:"uno" 1 Up ] migrations));
  Alcotest.check strings "missing"
    [ "version 2 (`two`) is applied but isn't in the code" ]
    (messages (problems [ entry 1 Up; entry 2 Up ] [ m1 ]))

let step_summary (s : step) =
  Format.asprintf "%d %s %s" s.version
    (match s.direction with Up -> "up" | Down -> "down")
    s.sql

let a_plan_moves_one_version_at_a_time () =
  Alcotest.check strings "up"
    [ "1 up CREATE TABLE one (id TEXT)"; "2 up CREATE TABLE two (id TEXT)" ]
    (List.map step_summary (ok_or_fail (plan ~current:0 ~target:2 migrations)));
  Alcotest.check strings "down"
    [ "2 down DROP TABLE two"; "1 down DROP TABLE one" ]
    (List.map step_summary (ok_or_fail (plan ~current:2 ~target:0 migrations)));
  Alcotest.check strings "stay" []
    (List.map step_summary (ok_or_fail (plan ~current:1 ~target:1 migrations)));
  Alcotest.check Alcotest.string "past the end"
    "no version 3: the versions are 0 to 2"
    (error_of (plan ~current:0 ~target:3 migrations));
  Alcotest.check Alcotest.string "below zero"
    "no version -1: the versions are 0 to 2"
    (error_of (plan ~current:0 ~target:(-1) migrations))

let an_edited_last_migration_reverts_with_its_old_down () =
  let stack =
    [
      entry 1 Up;
      entry ~checksum:"edited" ~down:(`Given (Some "DROP TABLE two_as_it_was"))
        2 Up;
    ]
  in
  match revert_edited stack migrations with
  | Some s ->
      Alcotest.check Alcotest.string "step" "2 down DROP TABLE two_as_it_was"
        (step_summary s)
  | None -> Alcotest.fail "expected a revert"

let only_the_last_edited_migration_reverts () =
  let none name stack =
    Alcotest.(check bool)
      name true
      (Option.is_none (revert_edited stack migrations))
  in
  none "nothing applied" [];
  none "unedited" [ entry 1 Up; entry 2 Up ];
  none "not the last" [ entry ~checksum:"edited" 1 Up ];
  none "no stored down"
    [ entry 1 Up; entry ~checksum:"edited" ~down:(`Given None) 2 Up ];
  none "renamed" [ entry 1 Up; entry ~checksum:"edited" ~name:"deux" 2 Up ]

(* Against a real database *)

let with_db f =
  let dir = Filename.temp_dir "git-nit-migrator" "" in
  Fun.protect
    ~finally:(fun () ->
      ignore (Sys.command (Format.asprintf "rm -rf %s" (Filename.quote dir))))
    (fun () ->
      Eio_main.run @@ fun stdenv ->
      Eio.Switch.run @@ fun sw ->
      let db =
        Db.open_ ~sw
          ~stdenv:(stdenv :> Caqti_eio.stdenv)
          (Filename.concat dir "test.db")
      in
      Fun.protect ~finally:(fun () -> Db.close db) (fun () -> f db))

let tables_sql =
  Db.Sql.v
    Ty.(unit -->* string)
    "SELECT name FROM sqlite_schema WHERE type = 'table' AND name IN ('one', \
     'two')"

let tables db =
  List.sort String.compare (Db.read db (fun tx -> Db.collect tx tables_sql ()))

let columns_sql =
  Db.Sql.v Ty.(unit -->* string) "SELECT name FROM pragma_table_info('two')"

let run db last ~target ms =
  match Migrator.run db last ~target ms with
  | Ok () -> []
  | Error ps -> messages ps

let migrating_up_and_down () =
  with_db (fun db ->
      Alcotest.check strings "up" [] (run db Frozen ~target:2 migrations);
      Alcotest.check strings "tables" [ "one"; "two" ] (tables db);
      Alcotest.check strings "again does nothing" []
        (run db Frozen ~target:2 migrations);
      Alcotest.check strings "down" [] (run db Frozen ~target:0 migrations);
      Alcotest.check strings "no tables" [] (tables db))

let an_edited_migration_is_refused_when_frozen () =
  with_db (fun db ->
      ignore (run db Frozen ~target:2 migrations);
      let edited =
        [ m1; { m2 with up = "CREATE TABLE two (id TEXT, n INTEGER)" } ]
      in
      Alcotest.check strings "refused"
        [ "version 2 (`two`) was edited after it was applied" ]
        (run db Frozen ~target:2 edited);
      Alcotest.check strings "unchanged" [ "one"; "two" ] (tables db))

let an_edited_last_migration_is_redone_when_mutable () =
  with_db (fun db ->
      ignore (run db Frozen ~target:2 migrations);
      let edited =
        [ m1; { m2 with up = "CREATE TABLE two (id TEXT, n INTEGER)" } ]
      in
      Alcotest.check strings "redone" [] (run db Mutable ~target:2 edited);
      Alcotest.check strings "new schema" [ "id"; "n" ]
        (Db.read db (fun tx -> Db.collect tx columns_sql ()));
      Alcotest.check strings "then it's current" []
        (run db Frozen ~target:2 edited))

let the_log_is_append_only () =
  with_db (fun db ->
      ignore (run db Frozen ~target:1 migrations);
      let refused sql =
        match Db.write db (fun tx -> Db.exec_script tx sql) with
        | () -> Alcotest.failf "expected %s to fail" sql
        | exception Caqti.Error.Exn e ->
            let msg = Caqti.Error.show e in
            Alcotest.(check bool)
              msg true
              (Str_contains.contains msg "append-only")
      in
      refused "UPDATE migration_log SET name = 'other'";
      refused "DELETE FROM migration_log")

let tests =
  let case name f = Alcotest.test_case name `Quick f in
  [
    case "a checksum is of the exact sql" a_checksum_is_of_the_exact_sql;
    case "replaying leaves the ups not reverted"
      replaying_leaves_the_ups_not_reverted;
    case "a log out of order is refused" a_log_out_of_order_is_refused;
    case "applied migrations must match the code"
      applied_migrations_must_match_the_code;
    case "a plan moves one version at a time" a_plan_moves_one_version_at_a_time;
    case "an edited last migration reverts with its old down"
      an_edited_last_migration_reverts_with_its_old_down;
    case "only the last edited migration reverts"
      only_the_last_edited_migration_reverts;
    case "migrating up and down" migrating_up_and_down;
    case "an edited migration is refused when frozen"
      an_edited_migration_is_refused_when_frozen;
    case "an edited last migration is redone when mutable"
      an_edited_last_migration_is_redone_when_mutable;
    case "the log is append-only" the_log_is_append_only;
  ]
