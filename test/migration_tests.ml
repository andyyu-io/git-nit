open Model
open Review
open Database
open Storage
open Types
open Fixtures

let as_ name dir f =
  Eio_main.run @@ fun stdenv ->
  Session.with_open stdenv ~dir:(Path.of_string dir)
    ~actor:(Named { name = Author.of_string name; kind = `Person })
    f

let with_db path f =
  Eio_main.run @@ fun stdenv ->
  Eio.Switch.run @@ fun sw ->
  let db = Db.open_ ~sw ~stdenv:(stdenv :> Caqti_eio.stdenv) path in
  Fun.protect ~finally:(fun () -> Db.close db) (fun () -> f db)

let migrate db target =
  match Migrator.run db Frozen ~target Migrations.all with
  | Ok () -> ()
  | Error _ -> Alcotest.failf "migrating to version %d failed" target

(* The first column of what [sql] selects. Not through [Db.Sql], which would have
   the query plan test check it against the latest schema. *)
let rows path sql =
  let db = Sqlite3.db_open ~mode:`READONLY (Path.to_string path) in
  let found = ref [] in
  let rc =
    Sqlite3.exec_no_headers db sql ~cb:(fun row ->
        found := Option.get row.(0) :: !found)
  in
  if not (Sqlite3.Rc.is_success rc) then
    Alcotest.failf "%s: %s" (Sqlite3.errmsg db) sql;
  ignore (Sqlite3.db_close db);
  List.rev !found

(* Rows in every table that refers to a patchset: a review of two patchsets,
   with a thread addressed on the second, and a draft. *)
let review_with_history dir =
  let rid =
    as_ "agent" dir @@ fun session ->
    (Reviews.request session ~title:"Change a" ~body:"" ~base:"main" ()).id
  in
  let start line session =
    ignore
      (Drafts.comment session rid
         {
           path = Path.of_string "a.txt";
           side = `New;
           lines = lines line line;
           body = "why?";
           suggestion = None;
         })
  in
  let submit session = ignore (Drafts.submit session rid None ~body:None) in
  as_ "you" dir (fun session ->
      start 2 session;
      submit session);
  sh dir "echo five >> a.txt && git commit -q -am more";
  as_ "agent" dir (fun session ->
      ignore
        (Drafts.set_state session rid (Thread_no.of_int 1) `Addressed ~body:None);
      submit session);
  as_ "you" dir (start 1);
  rid

(* All that is read of the review, as JSON. *)
let everything dir rid =
  as_ "you" dir @@ fun session ->
  [
    Api_j.string_of_review_detail (Reviews.show session rid);
    Api_j.string_of_draft (Drafts.show session rid);
    Api_j.string_of_event_page
      (Events.since session (Event_seq.of_int 0) ~limit:10);
  ]

let strings = Alcotest.(list string)

(* Every column that holds a patchset's number, under its older name. *)
let references =
  {|
    SELECT 'batch ' || revision FROM batches
    UNION ALL SELECT 'thread ' || revision FROM threads
    UNION ALL SELECT 'state ' || revision FROM state_changes
    UNION ALL SELECT 'draft ' || revision FROM draft_entries
    UNION ALL SELECT kind || ' ' || revision FROM events
      WHERE revision IS NOT NULL
    UNION ALL SELECT 'recorded ' || n FROM revisions
    ORDER BY 1
  |}

let broken_references = {|SELECT "table" FROM pragma_foreign_key_check|}

let rows_survive_down_and_up () =
  with_repo @@ fun dir ->
  let rid = review_with_history dir in
  let before = everything dir rid in
  let path = Store.path ~common_dir:(git_dir dir) in
  with_db path (fun db ->
      migrate db 4;
      Alcotest.check strings "under the older names"
        [
          "batch 1";
          "batch 2";
          "draft 2";
          "recorded 1";
          "recorded 2";
          "revision 1";
          "revision 2";
          "state 2";
          "thread 1";
        ]
        (rows path references);
      Alcotest.check strings "references hold when down" []
        (rows path broken_references);
      migrate db 5;
      Alcotest.check strings "references hold when up" []
        (rows path broken_references));
  Alcotest.check strings "unchanged" before (everything dir rid)

(* Run [sql] at [version], and check SQLite refuses it with an error that
   mentions [naming]. *)
let refused db ~naming version sql =
  migrate db version;
  match Db.write db (fun tx -> Db.exec_script tx sql) with
  | () -> Alcotest.failf "expected version %d to refuse it" version
  | exception Caqti.Error.Exn e ->
      Alcotest.(check bool)
        (Format.asprintf "names %s" naming)
        true
        (Str_contains.contains (Caqti.Error.show e) naming)

let a_missing_patchset_is_refused () =
  with_repo @@ fun dir ->
  ignore (review_with_history dir);
  with_db (Store.path ~common_dir:(git_dir dir)) @@ fun db ->
  refused db ~naming:"FOREIGN KEY" 5 "UPDATE threads SET patchset = 9";
  refused db ~naming:"FOREIGN KEY" 4 "UPDATE threads SET revision = 9"

let patchsets_take_their_review's_base () =
  with_repo @@ fun dir ->
  ignore (review_with_history dir);
  let path = Store.path ~common_dir:(git_dir dir) in
  with_db path (fun db ->
      migrate db 9;
      migrate db 10;
      refused db ~naming:"NOT NULL" 10 "UPDATE patchsets SET base_branch = NULL");
  Alcotest.check strings "base branches" [ "1 main"; "2 main" ]
    (rows path "SELECT n || ' ' || base_branch FROM patchsets ORDER BY n")

(* Every column that holds a snapshot's number, under the name before. *)
let patchset_references =
  {|
    SELECT 'batch ' || patchset FROM batches
    UNION ALL SELECT 'thread ' || patchset FROM threads
    UNION ALL SELECT 'state ' || patchset FROM state_changes
    UNION ALL SELECT 'draft ' || patchset FROM draft_entries
    UNION ALL SELECT kind || ' ' || patchset FROM events
      WHERE patchset IS NOT NULL
    UNION ALL SELECT 'recorded ' || n FROM patchsets
    ORDER BY 1
  |}

let snapshots_were_patchsets () =
  with_repo @@ fun dir ->
  let rid = review_with_history dir in
  let before = everything dir rid in
  let path = Store.path ~common_dir:(git_dir dir) in
  with_db path (fun db ->
      migrate db 10;
      Alcotest.check strings "under the name before"
        [
          "batch 1";
          "batch 2";
          "draft 2";
          "patchset 1";
          "patchset 2";
          "recorded 1";
          "recorded 2";
          "state 2";
          "thread 1";
        ]
        (rows path patchset_references);
      migrate db 11;
      Alcotest.check strings "references hold" [] (rows path broken_references));
  Alcotest.check strings "unchanged" before (everything dir rid)

let a_review_always_has_an_update_time () =
  with_repo @@ fun dir ->
  ignore (review_with_history dir);
  with_db (Store.path ~common_dir:(git_dir dir)) @@ fun db ->
  refused db ~naming:"NOT NULL" 9 "UPDATE reviews SET updated_at = NULL"

(* SQLite quotes the names it rewrites in a table's SQL. *)
let schema path =
  List.map
    (fun sql -> String.concat "" (String.split_on_char '"' sql))
    (rows path
       {|SELECT sql FROM sqlite_schema WHERE sql IS NOT NULL ORDER BY name|})

let down_restores_the_schema () =
  with_repo @@ fun dir ->
  let at name targets =
    let path = Path.(of_string dir / name) in
    with_db path (fun db -> List.iter (migrate db) targets);
    schema path
  in
  Alcotest.check strings "version 4" (at "a.db" [ 4 ]) (at "b.db" [ 5; 4 ]);
  Alcotest.check strings "version 5" (at "c.db" [ 5 ]) (at "d.db" [ 5; 4; 5 ]);
  Alcotest.check strings "version 5 from 6" (at "f.db" [ 5 ])
    (at "g.db" [ 6; 5 ]);
  Alcotest.check strings "version 6 from 7" (at "h.db" [ 6 ])
    (at "i.db" [ 7; 6 ]);
  Alcotest.check strings "version 8 from 9" (at "j.db" [ 8 ])
    (at "k.db" [ 9; 8 ]);
  Alcotest.check strings "version 9 from 10" (at "l.db" [ 9 ])
    (at "m.db" [ 10; 9 ]);
  Alcotest.check strings "version 10 from 11" (at "n.db" [ 10 ])
    (at "o.db" [ 11; 10 ]);
  Alcotest.check strings "version 11 from 12" (at "q.db" [ 11 ])
    (at "r.db" [ 12; 11 ]);
  Alcotest.check strings "nothing keeps the name patchset" []
    (List.filter
       (fun sql -> Str_contains.contains sql "patchset")
       (at "p.db" [ 11 ]));
  Alcotest.check strings "nothing keeps the older name" []
    (List.filter
       (fun sql -> Str_contains.contains sql "revision")
       (at "e.db" [ 5 ]))

let updates_come_from_events () =
  with_repo @@ fun dir ->
  ignore (review_with_history dir);
  let path = Store.path ~common_dir:(git_dir dir) in
  let updated () = rows path "SELECT updated_at FROM reviews" in
  let before = updated () in
  Alcotest.check strings "the last event's time" before
    (rows path "SELECT max(occurred_at) FROM events");
  with_db path (fun db ->
      migrate db 5;
      migrate db 6);
  Alcotest.check strings "found again" before (updated ())

let counts_come_from_reviews () =
  with_repo @@ fun dir ->
  ignore (review_with_history dir);
  let path = Store.path ~common_dir:(git_dir dir) in
  with_db path (fun db ->
      migrate db 6;
      migrate db 7);
  Alcotest.check strings "counted again" [ "open 1" ]
    (rows path "SELECT state || ' ' || reviews FROM review_counts")

let batch_comments_move_to_their_table () =
  with_repo @@ fun dir ->
  let rid = review_with_history dir in
  as_ "you" dir (fun session ->
      ignore (Drafts.submit session rid None ~body:(Some "Nice")));
  let path = Store.path ~common_dir:(git_dir dir) in
  let before = everything dir rid in
  with_db path (fun db ->
      migrate db 7;
      Alcotest.check strings "in the batch" [ "3 Nice" ]
        (rows path "SELECT n || ' ' || body FROM batches WHERE body IS NOT NULL");
      migrate db 8;
      Alcotest.check strings "references hold" [] (rows path broken_references));
  Alcotest.check strings "unchanged" before (everything dir rid)

let cursors_stay_within_the_events () =
  with_repo @@ fun dir ->
  let rid = review_with_history dir in
  as_ "you" dir (fun session ->
      ignore (Reviews.comment session rid ~body:"one");
      ignore (Reviews.comment session rid ~body:"two"));
  as_ "agent" dir (fun session -> ignore (Events.pending session rid));
  with_db (Store.path ~common_dir:(git_dir dir)) (fun db -> migrate db 7);
  as_ "you" dir (fun session ->
      ignore (Reviews.comment session rid ~body:"three"));
  as_ "agent" dir @@ fun session ->
  Alcotest.check Alcotest.int "the new comment is read" 1
    (List.length (Events.pending session rid))

(* Reviews as version 11 kept them, by their last verdict, if any. *)
let closed_reviews_end_by_their_last_verdict () =
  with_repo @@ fun dir ->
  let path = Path.(of_string dir / "old.db") in
  with_db path @@ fun db ->
  migrate db 11;
  Db.write db (fun tx ->
      Db.exec_script tx
        {|
INSERT INTO authors (name, kind) VALUES ('old', 'person');
INSERT INTO reviews
  (id, title, body, author, branch, base, state, created_at, updated_at, closed_by, closed_at)
VALUES
  (1, '', '', 'old', 'a', 'main', 'closed', '1', '1', 'old', '2'),
  (2, '', '', 'old', 'a', 'main', 'closed', '1', '1', 'old', '2'),
  (3, '', '', 'old', 'a', 'main', 'closed', '1', '1', 'old', '2'),
  (4, '', '', 'old', 'a', 'main', 'approved', '1', '1', NULL, NULL),
  (5, '', '', 'old', 'b', 'main', 'open', '1', '1', NULL, NULL);
INSERT INTO snapshots (review, n, base, head, seen_at, base_branch)
  SELECT id, 1, 'x', 'y', '1', 'main' FROM reviews;
INSERT INTO batches (review, n, author, verdict, snapshot, submitted_at) VALUES
  (1, 1, 'old', 'request_changes', 1, '1'),
  (1, 2, 'old', 'approve', 1, '1'),
  (1, 3, 'old', 'comment', 1, '1'),
  (2, 1, 'old', 'approve', 1, '1'),
  (2, 2, 'old', 'request_changes', 1, '1'),
  (4, 1, 'old', 'approve', 1, '1');
|});
  let reviews () =
    rows path
      {|
        SELECT id || ' ' || state || ' ' || coalesce((
          SELECT group_concat(coalesce(verdict, 'null'), ',' ORDER BY n)
          FROM batches
          WHERE review = reviews.id), 'no batches')
        FROM reviews
        ORDER BY id
      |}
  in
  let counts () =
    rows path
      "SELECT state || ' ' || reviews FROM review_counts WHERE reviews > 0 \
       ORDER BY state"
  in
  let states_before = rows path "SELECT state FROM reviews ORDER BY id" in
  let counts_before = counts () in
  let verdicts () =
    rows path "SELECT verdict FROM batches ORDER BY review, n"
  in
  let verdicts_before = verdicts () in
  let migrated =
    [
      "1 merged request_changes,approve,null";
      "2 cancelled approve,request_changes";
      "3 cancelled no batches";
      "4 open approve";
      "5 open no batches";
    ]
  in
  migrate db 12;
  Alcotest.check strings "reviews" migrated (reviews ());
  Alcotest.check strings "counts"
    [ "cancelled 2"; "merged 1"; "open 2" ]
    (counts ());
  refused db ~naming:"UNIQUE" 12 "UPDATE reviews SET branch = 'a' WHERE id = 5";
  migrate db 11;
  Alcotest.check strings "states when down" states_before
    (rows path "SELECT state FROM reviews ORDER BY id");
  Alcotest.check strings "verdicts when down" verdicts_before (verdicts ());
  Alcotest.check strings "counts when down" counts_before (counts ());
  migrate db 12;
  Alcotest.check strings "and up again" migrated (reviews ())

let tests =
  [
    case "batch comments move to their table" batch_comments_move_to_their_table;
    case "cursors stay within the events" cursors_stay_within_the_events;
    case "counts come from reviews" counts_come_from_reviews;
    case "updates come from events" updates_come_from_events;
    case "rows survive down and up" rows_survive_down_and_up;
    case "a missing patchset is refused" a_missing_patchset_is_refused;
    case "patchsets take their review's base" patchsets_take_their_review's_base;
    case "snapshots were patchsets" snapshots_were_patchsets;
    case "a review always has an update time" a_review_always_has_an_update_time;
    case "closed reviews end by their last verdict"
      closed_reviews_end_by_their_last_verdict;
    case "down restores the schema" down_restores_the_schema;
  ]
