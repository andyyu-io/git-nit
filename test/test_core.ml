open Git_nit
open Types

(* A repository with a base branch [main] and a branch [feature] that changes
   a.txt, checked out. *)

let sh dir cmd =
  let full =
    Format.asprintf
      "cd %s && GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 \
       GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t \
       GIT_COMMITTER_EMAIL=t@t %s > /dev/null 2>&1"
      (Filename.quote dir) cmd
  in
  if Sys.command full <> 0 then Alcotest.failf "setup failed: %s" cmd

let write dir path text =
  Out_channel.with_open_text (Filename.concat dir path) (fun oc ->
      output_string oc text)

let with_repo f =
  let dir = Filename.temp_dir "git-nit-test" "" in
  Fun.protect
    ~finally:(fun () ->
      ignore (Sys.command (Format.asprintf "rm -rf %s" (Filename.quote dir))))
    (fun () ->
      sh dir "git init -q -b main";
      write dir "a.txt" {|one
two
three
|};
      write dir "b.txt" {|bee
|};
      sh dir "git add -A && git commit -q -m base";
      sh dir "git checkout -q -b feature";
      write dir "a.txt" {|one
two changed
three
four
|};
      sh dir "git commit -q -am change";
      f dir)

let agent = Author.of_string "agent"
let you = Author.of_string "you"

let as_ actor dir f =
  Eio_main.run (fun stdenv -> Core.with_env stdenv ~dir ~actor f)

let request dir =
  as_ agent dir (fun env ->
      (Core.request env ~title:"Change a" ~body:"" ~base:"main").id)

let lines first last : Line_range.t = { first; last }

let new_thread ?(side = `New) ?(path = "a.txt") ?(body = "why?") range :
    New_thread.t =
  { path; side; lines = range; body; suggestion = None }

let expect_error kind f =
  match f () with
  | _ -> Alcotest.failf "expected the error %s" kind
  | exception Error.Error e ->
      Alcotest.(check string) "error kind" kind (Error.kind e)

let kinds events =
  List.map
    (function
      | `Revision _ -> "revision" | `Batch _ -> "batch" | `Closed _ -> "closed")
    events

let int = Alcotest.int
let string = Alcotest.string
let strings = Alcotest.(list string)

(* Reviews *)

let request_records_the_first_revision () =
  with_repo (fun dir ->
      let rid = request dir in
      as_ you dir (fun env ->
          let d = Core.show env rid in
          Alcotest.check int "revisions" 1 (List.length d.revisions);
          Alcotest.check string "state" "open" (Review_state.to_string d.state);
          Alcotest.check string "branch" "feature" d.branch))

let request_twice_on_a_branch_fails () =
  with_repo (fun dir ->
      ignore (request dir);
      expect_error "open_review_exists" (fun () -> request dir))

let request_on_a_detached_head_fails () =
  with_repo (fun dir ->
      sh dir "git checkout -q --detach";
      expect_error "detached_head" (fun () -> request dir))

let request_with_a_missing_base_fails () =
  with_repo (fun dir ->
      expect_error "branch_not_found" (fun () ->
          as_ agent dir (fun env ->
              Core.request env ~title:"t" ~body:"" ~base:"trunk")))

let unknown_review_fails () =
  with_repo (fun dir ->
      expect_error "review_not_found" (fun () ->
          as_ you dir (fun env -> Core.show env (Review_id.of_int 42))))

(* Drafts *)

let drafts_are_hidden_until_submitted () =
  with_repo (fun dir ->
      let rid = request dir in
      let t =
        as_ you dir (fun env -> Core.comment env rid (new_thread (lines 2 2)))
      in
      Alcotest.check string "quoted" "two changed" t.quoted;
      Alcotest.(check bool) "draft" true (List.hd t.comments).draft;
      as_ agent dir (fun env ->
          Alcotest.check int "agent sees no threads" 0
            (List.length (Core.threads env rid None)));
      as_ you dir (fun env -> ignore (Core.submit env rid `Comment ~body:None));
      as_ agent dir (fun env ->
          let ts = Core.threads env rid None in
          Alcotest.check int "agent sees the thread" 1 (List.length ts);
          Alcotest.(check bool)
            "draft" false (List.hd (List.hd ts).comments).draft;
          Alcotest.check strings "events" [ "batch" ]
            (kinds (Core.pending_events env rid));
          Alcotest.check strings "events are seen once" []
            (kinds (Core.pending_events env rid))))

let own_events_are_not_reported () =
  with_repo (fun dir ->
      let rid = request dir in
      as_ you dir (fun env ->
          ignore (Core.comment env rid (new_thread (lines 1 1)));
          ignore (Core.submit env rid `Comment ~body:None);
          Alcotest.check strings "events" [ "revision" ]
            (kinds (Core.pending_events env rid))))

let nothing_to_submit_fails () =
  with_repo (fun dir ->
      let rid = request dir in
      expect_error "nothing_to_submit" (fun () ->
          as_ you dir (fun env -> Core.submit env rid `Comment ~body:None)))

let a_body_alone_can_be_submitted () =
  with_repo (fun dir ->
      let rid = request dir in
      as_ you dir (fun env ->
          let b =
            Core.submit env rid `Comment ~body:(Some "looks reasonable")
          in
          Alcotest.check int "threads" 0 (List.length b.threads)))

(* Lines *)

let backwards_range_fails () =
  with_repo (fun dir ->
      let rid = request dir in
      expect_error "invalid_line_range" (fun () ->
          as_ you dir (fun env -> Core.comment env rid (new_thread (lines 3 2)))))

let line_zero_fails () =
  with_repo (fun dir ->
      let rid = request dir in
      expect_error "invalid_line_range" (fun () ->
          as_ you dir (fun env -> Core.comment env rid (new_thread (lines 0 1)))))

let lines_past_the_end_fail () =
  with_repo (fun dir ->
      let rid = request dir in
      expect_error "lines_out_of_range" (fun () ->
          as_ you dir (fun env -> Core.comment env rid (new_thread (lines 4 5)))))

let old_side_has_the_base_file () =
  with_repo (fun dir ->
      let rid = request dir in
      as_ you dir (fun env ->
          let t = Core.comment env rid (new_thread ~side:`Old (lines 2 2)) in
          Alcotest.check string "quoted" "two" t.quoted);
      expect_error "lines_out_of_range" (fun () ->
          as_ you dir (fun env ->
              Core.comment env rid (new_thread ~side:`Old (lines 4 4)))))

let missing_path_fails () =
  with_repo (fun dir ->
      let rid = request dir in
      expect_error "path_not_in_revision" (fun () ->
          as_ you dir (fun env ->
              Core.comment env rid (new_thread ~path:"nope.txt" (lines 1 1)))))

(* Roles and states *)

let only_reviewers_approve () =
  with_repo (fun dir ->
      let rid = request dir in
      expect_error "reviewer_only" (fun () ->
          as_ agent dir (fun env -> Core.submit env rid `Approve ~body:None)))

let only_the_author_addresses () =
  with_repo (fun dir ->
      let rid = request dir in
      let t =
        as_ you dir (fun env -> Core.comment env rid (new_thread (lines 1 1)))
      in
      expect_error "author_only" (fun () ->
          as_ you dir (fun env -> Core.addressed env rid t.n ~body:None)))

let only_the_author_closes () =
  with_repo (fun dir ->
      let rid = request dir in
      expect_error "author_only" (fun () ->
          as_ you dir (fun env -> Core.close env rid)))

let reopening_an_open_thread_fails () =
  with_repo (fun dir ->
      let rid = request dir in
      as_ you dir (fun env ->
          let t = Core.comment env rid (new_thread (lines 1 1)) in
          expect_error "invalid_thread_transition" (fun () ->
              Core.reopen env rid t.n ~body:None)))

let addressing_twice_fails () =
  with_repo (fun dir ->
      let rid = request dir in
      let t =
        as_ you dir (fun env -> Core.comment env rid (new_thread (lines 1 1)))
      in
      as_ you dir (fun env -> ignore (Core.submit env rid `Comment ~body:None));
      as_ agent dir (fun env ->
          ignore (Core.addressed env rid t.n ~body:None);
          expect_error "invalid_thread_transition" (fun () ->
              Core.addressed env rid t.n ~body:None)))

let a_closed_review_takes_nothing () =
  with_repo (fun dir ->
      let rid = request dir in
      as_ agent dir (fun env -> ignore (Core.close env rid));
      expect_error "review_closed" (fun () ->
          as_ you dir (fun env -> Core.comment env rid (new_thread (lines 1 1)))))

let the_review_loop () =
  with_repo (fun dir ->
      let rid = request dir in
      let t =
        as_ you dir (fun env ->
            let t = Core.comment env rid (new_thread (lines 2 2)) in
            ignore (Core.submit env rid `Request_changes ~body:None);
            t)
      in
      sh dir
        "printf 'one\n\
         two fixed\n\
         three\n\
         four\n\
         ' > a.txt && git commit -q -am fix";
      as_ agent dir (fun env ->
          let pending = Core.addressed env rid t.n ~body:(Some "fixed") in
          Alcotest.check string "pending" "addressed"
            (Option.fold ~none:"none" ~some:Thread_state.to_string
               pending.pending_state);
          Alcotest.check string "published state" "open"
            (Thread_state.to_string pending.state);
          ignore (Core.submit env rid `Comment ~body:None));
      as_ you dir (fun env ->
          Alcotest.check strings "events"
            [ "revision"; "revision"; "batch" ]
            (kinds (Core.pending_events env rid));
          let seen = List.hd (Core.threads env rid None) in
          Alcotest.check string "state" "addressed"
            (Thread_state.to_string seen.state);
          Alcotest.(check (option int))
            "addressed in" (Some 2)
            (Option.map Revision_no.to_int seen.addressed_in);
          Alcotest.check string "anchor" "outdated"
            (Anchor.to_string seen.anchor);
          ignore (Core.resolve env rid t.n);
          ignore (Core.submit env rid `Approve ~body:None);
          Alcotest.check string "review" "approved"
            (Review_state.to_string (Core.show env rid).state));
      as_ agent dir (fun env ->
          ignore (Core.close env rid);
          Alcotest.check string "thread" "resolved"
            (Thread_state.to_string (List.hd (Core.threads env rid None)).state)))

let threads_on_unchanged_files_stay_current () =
  with_repo (fun dir ->
      let rid = request dir in
      as_ you dir (fun env ->
          ignore (Core.comment env rid (new_thread ~path:"b.txt" (lines 1 1))));
      sh dir "printf 'one\n' > a.txt && git commit -q -am more";
      as_ you dir (fun env ->
          let t = List.hd (Core.threads env rid None) in
          Alcotest.check string "anchor" "current" (Anchor.to_string t.anchor)))

let watch_once_returns_waiting_events () =
  with_repo (fun dir ->
      let rid = request dir in
      as_ you dir (fun env ->
          let seen = ref [] in
          Core.watch env rid Once (fun e -> seen := e :: !seen);
          Alcotest.check strings "events" [ "revision" ] (kinds !seen)))

(* JSON *)

let member k json = Yojson.Safe.Util.member k json

let json_shape () =
  with_repo (fun dir ->
      let rid = request dir in
      as_ you dir (fun env ->
          let t = Core.comment env rid (new_thread (lines 2 3)) in
          let j = Yojson.Safe.from_string (Api_j.string_of_thread t) in
          Alcotest.check string "state" {|"open"|}
            (Yojson.Safe.to_string (member "state" j));
          Alcotest.check string "end" "3"
            (Yojson.Safe.to_string (member "end" j));
          Alcotest.check string "no pending state" "null"
            (Yojson.Safe.to_string (member "pending_state" j));
          ignore (Core.submit env rid `Comment ~body:None));
      as_ agent dir (fun env ->
          match Core.pending_events env rid with
          | [ e ] ->
              let j = Yojson.Safe.from_string (Api_j.string_of_event e) in
              Alcotest.check string "kind" {|"batch"|}
                (Yojson.Safe.to_string (member "kind" j));
              Alcotest.(check bool)
                "round trip" true
                (Api_j.event_of_string (Api_j.string_of_event e) = e)
          | es -> Alcotest.failf "expected one event, got %d" (List.length es)))

let () =
  let case name f = Alcotest.test_case name `Quick f in
  Alcotest.run "git-nit core"
    [
      ( "reviews",
        [
          case "request records the first revision"
            request_records_the_first_revision;
          case "request twice on a branch fails" request_twice_on_a_branch_fails;
          case "request on a detached head fails"
            request_on_a_detached_head_fails;
          case "request with a missing base fails"
            request_with_a_missing_base_fails;
          case "unknown review fails" unknown_review_fails;
        ] );
      ( "drafts",
        [
          case "drafts are hidden until submitted"
            drafts_are_hidden_until_submitted;
          case "own events are not reported" own_events_are_not_reported;
          case "nothing to submit fails" nothing_to_submit_fails;
          case "a body alone can be submitted" a_body_alone_can_be_submitted;
        ] );
      ( "lines",
        [
          case "backwards range fails" backwards_range_fails;
          case "line zero fails" line_zero_fails;
          case "lines past the end fail" lines_past_the_end_fail;
          case "old side has the base file" old_side_has_the_base_file;
          case "missing path fails" missing_path_fails;
        ] );
      ( "roles and states",
        [
          case "only reviewers approve" only_reviewers_approve;
          case "only the author addresses" only_the_author_addresses;
          case "only the author closes" only_the_author_closes;
          case "reopening an open thread fails" reopening_an_open_thread_fails;
          case "addressing twice fails" addressing_twice_fails;
          case "a closed review takes nothing" a_closed_review_takes_nothing;
          case "the review loop" the_review_loop;
          case "threads on unchanged files stay current"
            threads_on_unchanged_files_stay_current;
          case "watch once returns waiting events"
            watch_once_returns_waiting_events;
        ] );
      ("json", [ case "json shape" json_shape ]);
    ]
