open Model
open Review
open Storage
open Types
open Fixtures

let claude : author = { name = Author.of_string "claude"; kind = `Agent }
let you : author = { name = Author.of_string "you"; kind = `Person }

let as_ (who : author) dir f =
  Eio_main.run (fun stdenv ->
      Core.with_env stdenv ~last_migration:Frozen ~dir ~actor:(Named who) f)

let as_other_kind (who : author) : author =
  match who.kind with
  | `Person -> { who with kind = `Agent }
  | `Agent -> { who with kind = `Person }

let string = Alcotest.string
let kind = Author_kind.to_string

let expect_mismatch f =
  match f () with
  | _ -> Alcotest.fail "expected author_kind_mismatch"
  | exception Error.Error e ->
      Alcotest.check string "error" "author_kind_mismatch" (Error.kind e)

let request who dir =
  as_ who dir (fun env ->
      (Core.request env ~title:"Change a" ~body:"" ~base:"main" ()).id)

let comment_and_submit who dir rid =
  as_ who dir (fun env ->
      ignore
        (Core.comment env rid
           {
             path = "a.txt";
             side = `New;
             lines = { first = 2; last = 2 };
             body = "why?";
             suggestion = None;
           });
      ignore (Core.submit env rid `Comment ~body:None))

let each_author_has_their_kind () =
  with_repo (fun dir ->
      let rid = request claude dir in
      comment_and_submit you dir rid;
      as_ you dir (fun env ->
          let d = Core.show env rid in
          Alcotest.check string "review author" "agent" (kind d.author.kind);
          let t = List.hd d.threads in
          Alcotest.check string "thread starter" "person"
            (kind t.created_by.kind);
          Alcotest.check string "comment author" "person"
            (kind (List.hd t.comments).author.kind);
          Alcotest.check string "batch author" "person"
            (kind (List.hd d.batches).author.kind));
      as_ claude dir (fun env ->
          Alcotest.check string "the actor" "agent" (kind (Core.actor env).kind);
          Alcotest.check string "draft author" "agent"
            (kind (Core.draft env rid).author.kind)))

let an_agent_cannot_act_as_a_person () =
  with_repo (fun dir ->
      let rid = request claude dir in
      let person = as_other_kind claude in
      expect_mismatch (fun () -> comment_and_submit person dir rid);
      expect_mismatch (fun () -> as_ person dir (fun env -> Core.close env rid));
      as_ person dir (fun env ->
          Alcotest.(check int)
            "reading still works" 1
            (List.length (Core.list env None));
          Alcotest.(check int)
            "nothing drafted" 0
            (List.length (Core.draft env rid).entries)))

let a_person_cannot_act_as_an_agent () =
  with_repo (fun dir ->
      let rid = request claude dir in
      comment_and_submit you dir rid;
      let agent = as_other_kind you in
      expect_mismatch (fun () ->
          as_ agent dir (fun env -> Core.submit env rid `Approve ~body:None)))

let the_mismatch_names_both_kinds () =
  with_repo (fun dir ->
      let rid = request claude dir in
      match as_ (as_other_kind claude) dir (fun env -> Core.close env rid) with
      | _ -> Alcotest.fail "expected a failure"
      | exception Error.Error e ->
          let f = json_object (Yojson.Safe.to_string (Error.json e)) in
          Alcotest.check string "author" {|"claude"|} (field "author" f);
          Alcotest.check string "acted as" {|"agent"|} (field "acted_as" f);
          Alcotest.check string "claimed" {|"person"|} (field "claimed" f);
          Alcotest.check string "message"
            {|"claude has acted as an agent and can't act as a person too: act under another name"|}
            (field "message" f))

(* A database written before authors had kinds: one review by [old]. *)
let names_from_before_kinds_are_people () =
  with_repo (fun dir ->
      let head = git_out dir [ "rev-parse"; "feature" ] in
      let base = git_out dir [ "rev-parse"; "main" ] in
      Eio_main.run (fun stdenv ->
          Eio.Switch.run (fun sw ->
              let db =
                Db.open_ ~sw
                  ~stdenv:(stdenv :> Caqti_eio.stdenv)
                  (Store.path ~common_dir:(Filename.concat dir ".git"))
              in
              (match Migrator.run db Frozen ~target:1 Migrations.all with
              | Ok () -> ()
              | Error _ -> Alcotest.fail "migrating to version 1 failed");
              Db.write db (fun tx ->
                  Db.exec_script tx
                    (Format.asprintf
                       {|INSERT INTO reviews (id, title, body, author, branch, base, state, created_at)
  VALUES (1, 'Old', '', 'old', 'feature', 'main', 'open', '2026-01-01T00:00:00.000000Z');
INSERT INTO revisions (review, n, base, head, seen_at)
  VALUES (1, 1, '%s', '%s', '2026-01-01T00:00:00.000000Z');|}
                       base head));
              Db.close db));
      let old : author = { name = Author.of_string "old"; kind = `Person } in
      as_ old dir (fun env ->
          Alcotest.check string "kind" "person"
            (kind (Core.show env (Review_id.of_int 1)).author.kind));
      expect_mismatch (fun () ->
          as_ (as_other_kind old) dir (fun env ->
              Core.close env (Review_id.of_int 1))))

let tests =
  let case name f = Alcotest.test_case name `Quick f in
  [
    case "each author has their kind" each_author_has_their_kind;
    case "an agent can't act as a person" an_agent_cannot_act_as_a_person;
    case "a person can't act as an agent" a_person_cannot_act_as_an_agent;
    case "the mismatch names both kinds" the_mismatch_names_both_kinds;
    case "names from before kinds are people" names_from_before_kinds_are_people;
  ]
