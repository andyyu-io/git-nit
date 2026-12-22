open Model
open Review
open Types
open Fixtures

(* What [git nit serve] indexes by itself. *)

let serve ?(index_poll = "0.1") dir f =
  Cli_tests.with_serve ~browser:Cli_tests.recording_browser
    [ "--no-open"; "--index-poll"; index_poll ]
    dir f

let head dir = git_out dir [ "rev-parse"; "HEAD" ]

let commit dir message =
  sh dir (Format.asprintf "git commit -q --allow-empty -m %s" message)

(* Whether [commit], by default the one checked out in [dir], has an index. *)
let indexed ?commit dir =
  match Code_index_tests.locate ?commit dir Definition "a.txt" (0, 0) with
  | (_ : string list) -> true
  | exception Error.Error (Commit_not_indexed _) -> false

let eventually_indexed ?commit dir =
  Cli_tests.eventually "the index" (fun () -> indexed ?commit dir)

(* A file outside what git tracks for the tests' commands to use. *)
let scratch dir name = Filename.concat dir (Filename.concat ".git" name)
let exists dir name = Sys.file_exists (scratch dir name)

(* Shell that writes an index of [worktree], by default [dir], and adds a line
   to the file [ran]. *)
let writes_index ?worktree dir =
  let worktree = Unix.realpath (Option.value worktree ~default:dir) in
  Out_channel.with_open_bin (scratch dir "one.scip") (fun channel ->
      output_string channel
        (Code_index_tests.scip_index worktree
           [
             Code_index_tests.(
               document "a.txt" [ occurrence ~role:Definition "x" (0, 0, 3) ]);
           ]));
  Format.asprintf "echo >> %s; cp %s $SCIP_OUTDIR" (scratch dir "ran")
    (scratch dir "one.scip")

let runs dir =
  if exists dir "ran" then String.length (Cli_tests.read (scratch dir "ran"))
  else 0

(* Longer than between two checks. *)
let over_a_check () = Unix.sleepf 0.5

let warnings (s : Cli_tests.serving) text =
  List.length
    (List.filter
       (fun line -> Str_contains.contains line text)
       (String.split_on_char '\n' (Cli_tests.read s.stderr)))

let with_review f =
  with_repo (fun dir ->
      ignore (Cli_tests.request ~as_:"agent" dir);
      f dir)

let a_reviews_heads_are_indexed () =
  with_review (fun dir ->
      Code_index_tests.set_command dir (writes_index dir);
      serve dir (fun s ->
          eventually_indexed dir;
          let first = head dir in
          commit dir "next";
          eventually_indexed dir;
          Alcotest.(check bool) "the first too" true (indexed ~commit:first dir);
          over_a_check ();
          Alcotest.(check int) "once each" 2 (runs dir);
          Alcotest.(check string) "quiet" "" (Cli_tests.read s.stderr)))

let only_live_reviews_are_indexed () =
  with_repo (fun dir ->
      Code_index_tests.set_command dir (writes_index dir);
      serve dir (fun _ ->
          over_a_check ();
          Alcotest.(check int) "no review" 0 (runs dir);
          let rid = Cli_tests.request ~as_:"agent" dir in
          eventually_indexed dir;
          ignore (Cli_tests.ok ~as_:"you" dir [ "close"; rid ]);
          commit dir "next";
          over_a_check ();
          Alcotest.(check int) "closed" 1 (runs dir)))

let another_worktrees_branch_is_indexed () =
  with_review (fun dir ->
      let other = scratch dir "other" in
      sh dir "git checkout -q main";
      serve dir (fun _ ->
          Code_index_tests.set_command dir (writes_index dir);
          over_a_check ();
          Alcotest.(check int) "checked out nowhere" 0 (runs dir);
          sh dir "git worktree add -q --detach .git/other feature";
          Code_index_tests.set_command other (writes_index ~worktree:other dir);
          sh other "git checkout -q feature";
          eventually_indexed ~commit:"feature" dir;
          Alcotest.(check bool) "not main" false (indexed ~commit:"main" dir)))

let a_worktree_without_a_command_uses_serves () =
  with_review (fun dir ->
      let other = scratch dir "other" in
      sh dir "git checkout -q main && git worktree add -q .git/other feature";
      Code_index_tests.set_command dir (writes_index ~worktree:other dir);
      serve dir (fun s ->
          eventually_indexed ~commit:"feature" dir;
          Alcotest.(check string) "quiet" "" (Cli_tests.read s.stderr)))

let uncommitted_changes_are_waited_for () =
  with_review (fun dir ->
      Code_index_tests.set_command dir (writes_index dir);
      write dir "a.txt" "changed";
      serve dir (fun s ->
          over_a_check ();
          Alcotest.(check int) "waiting" 0 (runs dir);
          sh dir "git checkout -q a.txt";
          eventually_indexed dir;
          Alcotest.(check string) "quiet" "" (Cli_tests.read s.stderr)))

let a_change_while_indexing_is_tried_again () =
  with_review (fun dir ->
      Code_index_tests.set_command dir
        (Format.asprintf
           "test -e %s || git commit -q --allow-empty -m meanwhile; %s"
           (scratch dir "ran") (writes_index dir));
      sh dir "git config user.name t && git config user.email t@t";
      serve dir (fun s ->
          eventually_indexed dir;
          Alcotest.(check int) "twice" 2 (runs dir);
          Alcotest.(check bool)
            "not the first commit" false
            (indexed ~commit:"HEAD~1" dir);
          Alcotest.(check string) "quiet" "" (Cli_tests.read s.stderr)))

let a_failed_commit_is_not_tried_again () =
  with_review (fun dir ->
      Code_index_tests.set_command dir
        (Format.asprintf "echo why; %s; test -e %s" (writes_index dir)
           (scratch dir "works"));
      serve dir (fun s ->
          let failures () = warnings s "exited with code 1" in
          Cli_tests.eventually "the failure" (fun () -> failures () = 1);
          Alcotest.(check int)
            "names the log" 1
            (warnings s "git-nit-index.log");
          Alcotest.(check string)
            "the log" "why"
            (String.trim (Cli_tests.read (scratch dir "git-nit-index.log")));
          write dir ".git/works" "";
          over_a_check ();
          Alcotest.(check int) "ran once" 1 (runs dir);
          Alcotest.(check int) "said once" 1 (failures ());
          commit dir "next";
          eventually_indexed dir;
          Alcotest.(check int) "ran for the next" 2 (runs dir)))

let an_answer_is_picked_up () =
  with_review (fun dir ->
      write dir Index_command.file
        (Format.asprintf {|[index]
	command = "%s"
|} (writes_index dir));
      serve dir (fun s ->
          let asked () = warnings s "run `git nit allow`" in
          over_a_check ();
          Alcotest.(check int) "asked once" 1 (asked ());
          ignore (Cli_tests.ok ~as_:"you" dir [ "deny" ]);
          over_a_check ();
          Alcotest.(check int) "denied" 0 (runs dir);
          ignore (Cli_tests.ok ~as_:"you" dir [ "allow" ]);
          eventually_indexed dir;
          Alcotest.(check int) "still once" 1 (asked ())))

let a_malformed_file_is_a_warning () =
  with_review (fun dir ->
      serve dir (fun s ->
          write dir Index_command.file "[index";
          Cli_tests.eventually "the warning" (fun () ->
              warnings s "bad config" = 1);
          over_a_check ();
          Alcotest.(check int) "once" 1 (warnings s "bad config");
          Code_index_tests.set_command dir (writes_index dir);
          eventually_indexed dir))

(* The status of a GET, which fails after 1 s. *)
let get url =
  Eio_main.run (fun stdenv ->
      Eio.Time.with_timeout_exn (Eio.Stdenv.clock stdenv) 1.0 (fun () ->
          Eio.Switch.run (fun sw ->
              let client =
                Cohttp_eio.Client.make ~https:None (Eio.Stdenv.net stdenv)
              in
              let response, _ =
                Cohttp_eio.Client.get client ~sw (Uri.of_string url)
              in
              Http.Status.to_int (Http.Response.status response))))

(* Serves a review whose command is still running while [f] does. *)
let with_slow_command f =
  with_review (fun dir ->
      Code_index_tests.set_command dir
        (Format.asprintf "echo > %s; while ! test -e %s; do sleep 0.05; done"
           (scratch dir "started") (scratch dir "done"));
      serve dir (fun s ->
          Cli_tests.eventually "the command" (fun () -> exists dir "started");
          Fun.protect
            ~finally:(fun () -> write dir ".git/done" "")
            (fun () -> f dir s)))

let the_server_answers_meanwhile () =
  with_slow_command (fun dir s ->
      Alcotest.(check int)
        "reviews" 200
        (get (Format.asprintf "%sapi/reviews" s.url));
      Alcotest.(check int)
        "no index yet" 404
        (get
           (Format.asprintf
              "%sapi/commits/%s/definition?path=a.txt&line=0&character=0" s.url
              (head dir))))

(* The states of commits, as the web API gives them. *)

let index_state body = Api_j.index_state_of_string body

(* The variant's name, and what it says about where to look or what failed. *)
let describe : index_state -> string = function
  | `Indexed -> "indexed"
  | `Indexing { worktree; command = _; started_at = _; last_line } ->
      Format.asprintf "indexing %s%s" worktree
        (Option.fold last_line ~none:"" ~some:(Format.asprintf ": %s"))
  | `Queued at -> Format.asprintf "queued %s" at.worktree
  | `Uncommitted_changes at ->
      Format.asprintf "uncommitted_changes %s" at.worktree
  | `Not_allowed from ->
      Format.asprintf "not_allowed %s in %s" from.command from.source
  | `Denied from -> Format.asprintf "denied %s in %s" from.command from.source
  | `Failed { problem; log_file } ->
      Format.asprintf "failed %s %s"
        (Option.value problem.error ~default:"-")
        (Filename.basename log_file)
  | `Unreadable problem ->
      Format.asprintf "unreadable %s" (Option.value problem.error ~default:"-")
  | `Not_checked_out { branch } ->
      Format.asprintf "not_checked_out %s" (Option.value branch ~default:"-")
  | `Not_followed -> "not_followed"
  | `No_command -> "no_command"

let state_path commit = Format.asprintf "/api/commits/%s/index" commit

let check_state (s : Server_tests.server) what expected commit =
  Alcotest.(check string)
    what expected
    (describe
       (index_state
          (Server_tests.get s
             (state_path (git_out s.dir [ "rev-parse"; commit ])))))

let set_unanswered_command (s : Server_tests.server) command =
  write s.dir Index_command.file
    (Format.asprintf {|[index]
	command = %s
|} command)

let answer (s : Server_tests.server) ~approved =
  s.as_ Server_tests.you (fun env ->
      ignore (Core.approve_index_command env ~approved))

let queued (s : Server_tests.server) =
  Format.asprintf "queued %s" (Unix.realpath s.dir)

let a_commit_without_an_index_says_what_it_waits_for () =
  Server_tests.with_server (fun s ->
      let check = check_state s in
      check "no .git-nit" "no_command" "feature";
      set_unanswered_command s "make scip";
      check "unanswered"
        (Format.asprintf "not_allowed make scip in %s" (Unix.realpath s.dir))
        "feature";
      check "a commit without one uses serve's" "not_checked_out main" "main";
      answer s ~approved:false;
      check "denied"
        (Format.asprintf "denied make scip in %s" (Unix.realpath s.dir))
        "feature";
      answer s ~approved:true;
      check "allowed" (queued s) "feature";
      write s.dir "a.txt" "changed";
      check "changed"
        (Format.asprintf "uncommitted_changes %s" (Unix.realpath s.dir))
        "feature")

let only_a_checked_out_head_is_queued () =
  Server_tests.with_server (fun s ->
      let check = check_state s in
      set_unanswered_command s "make scip";
      answer s ~approved:true;
      sh s.dir
        "git add .git-nit && git commit -q -m command && git commit -q \
         --allow-empty -m next";
      check "the head" (queued s) "feature";
      check "an older commit" "not_checked_out -" "feature~1";
      sh s.dir "git checkout -q main";
      check "not checked out" "not_checked_out feature" "feature")

let an_unreadable_command_or_answer_says_so () =
  Server_tests.with_server (fun s ->
      let check = check_state s in
      set_unanswered_command s "make scip";
      answer s ~approved:true;
      sh s.dir "git config 'nit.index-command.make scip.approved' maybe";
      check "a bad answer" "unreadable invalid_index_approval" "feature";
      answer s ~approved:true;
      write s.dir Index_command.file "[index";
      check "a bad file" "unreadable git_failed" "feature")

let an_indexed_commit_says_so () =
  Server_tests.with_server (fun s ->
      Code_index_tests.set_server_command s;
      sh s.dir "git add .git-nit && git commit -q -m indexed";
      s.as_ Server_tests.you Code_index_tests.answer_and_index;
      check_state s "indexed" "indexed" "feature";
      Server_tests.fails 404 "commit_not_found"
        (s.call `GET (state_path (String.make 40 '0'))))

(* The state of a commit, by default the one checked out in [dir], from a server
   process. *)
let served_state ?(meth = `GET) (s : Cli_tests.serving) dir =
  let url = Uri.of_string s.url in
  Eio_main.run (fun stdenv ->
      Eio.Switch.run (fun sw ->
          let client =
            Cohttp_eio.Client.make ~https:None (Eio.Stdenv.net stdenv)
          in
          let _, body =
            Cohttp_eio.Client.call client ~sw meth
              (Uri.with_path url (state_path (head dir)))
          in
          describe
            (index_state Eio.Buf_read.(parse_exn take_all body ~max_size:65536))))

let a_worktrees_own_command_wins () =
  Server_tests.with_server (fun s ->
      let dir = s.dir in
      let other = scratch dir "other" in
      sh dir "git checkout -q main && git worktree add -q .git/other feature";
      let check what expected =
        Alcotest.(check string)
          what expected
          (describe
             (index_state (Server_tests.get s (state_path (head other)))))
      in
      let set dir command =
        write dir Index_command.file
          (Format.asprintf {|[index]
	command = %s
|} command)
      in
      check "neither has one" "no_command";
      set dir "serves";
      check "serve's"
        (Format.asprintf "not_allowed serves in %s" (Unix.realpath dir));
      s.as_ Server_tests.you (fun env ->
          ignore (Core.approve_index_command env ~approved:true));
      check "allowed" (Format.asprintf "queued %s" (Unix.realpath other));
      set other "its own";
      check "its own"
        (Format.asprintf "not_allowed its own in %s" (Unix.realpath other));
      write other Index_command.file "";
      check "its own sets none" "no_command")

let the_state_follows_the_command () =
  with_review (fun dir ->
      let go = scratch dir "go" in
      Code_index_tests.set_command dir
        (Format.asprintf
           "while ! test -e %s; do sleep 0.05; done; rm %s; %s; test ! -e %s" go
           go (writes_index dir) (scratch dir "fails"));
      serve dir (fun s ->
          let eventually state =
            Cli_tests.eventually state (fun () ->
                String.equal state (served_state s dir))
          in
          let finish () = write dir ".git/go" "" in
          eventually (Format.asprintf "indexing %s" (Unix.realpath dir));
          write dir ".git/fails" "";
          finish ();
          eventually "failed index_command_failed git-nit-index.log";
          Sys.remove (scratch dir "fails");
          commit dir "next";
          eventually (Format.asprintf "indexing %s" (Unix.realpath dir));
          finish ();
          eventually "indexed"))

let view s dir = served_state ~meth:`POST s dir

let worktree dir name start =
  sh dir (Format.asprintf "git worktree add -q .git/%s %s" name start);
  scratch dir name

(* What the command has run in, in order, when it notes it with [notes]. *)
let notes dir = Format.asprintf "pwd >> %s" (scratch dir "order")

let ran_in dir =
  if exists dir "order" then
    List.map Filename.basename
      (List.filter
         (fun line -> not (String.equal line ""))
         (String.split_on_char '\n' (Cli_tests.read (scratch dir "order"))))
  else []

let a_viewed_commit_goes_first () =
  with_review (fun dir ->
      let add name =
        let other = worktree dir name (Format.asprintf "-b %s main" name) in
        commit other name;
        other
      in
      let waiting = add "a-reviewed" in
      ignore (Cli_tests.request ~as_:"agent" waiting);
      let viewed = add "viewed" in
      Code_index_tests.set_command dir
        (Format.asprintf "%s; while ! test -e %s; do sleep 0.05; done; exit 1"
           (notes dir) (scratch dir "go"));
      serve dir (fun s ->
          Cli_tests.eventually "the first" (fun () ->
              List.length (ran_in dir) = 1);
          Alcotest.(check string)
            "queued"
            (Format.asprintf "queued %s" (Unix.realpath viewed))
            (view s viewed);
          write dir ".git/go" "";
          Cli_tests.eventually "all three" (fun () ->
              List.length (ran_in dir) = 3);
          Alcotest.(check (list string))
            "order"
            [ Filename.basename dir; "viewed"; "a-reviewed" ]
            (ran_in dir)))

let a_viewed_commit_does_not_wait_for_a_check () =
  with_repo (fun dir ->
      Code_index_tests.set_command dir (writes_index dir);
      serve ~index_poll:"3600" dir (fun s ->
          over_a_check ();
          Alcotest.(check bool) "not viewed" false (indexed dir);
          ignore (view s dir);
          eventually_indexed dir))

let without_a_review_it_is_indexed_when_viewed () =
  with_repo (fun dir ->
      Code_index_tests.set_command dir (writes_index dir);
      serve dir (fun s ->
          let once_viewed what =
            over_a_check ();
            Alcotest.(check string) what "not_followed" (served_state s dir);
            Alcotest.(check bool) what false (indexed dir);
            ignore (view s dir);
            eventually_indexed dir
          in
          once_viewed "a branch";
          sh dir "git checkout -q --detach";
          commit dir "detached";
          once_viewed "a detached head"))

let a_failed_commit_is_not_rerun_when_viewed () =
  with_repo (fun dir ->
      Code_index_tests.set_command dir
        (Format.asprintf "%s; exit 1" (notes dir));
      serve dir (fun s ->
          ignore (view s dir);
          let failed = "failed index_command_failed git-nit-index.log" in
          Cli_tests.eventually failed (fun () ->
              String.equal failed (served_state s dir));
          Alcotest.(check string) "viewed again" failed (view s dir);
          over_a_check ();
          Alcotest.(check int) "once" 1 (List.length (ran_in dir))))

let viewing_does_not_allow_the_command () =
  with_repo (fun dir ->
      let root = Unix.realpath dir in
      serve dir (fun s ->
          let check what approved expected =
            Code_index_tests.set_command ~approved dir (notes dir);
            Alcotest.(check string)
              what
              (Format.asprintf "%s %s in %s" expected (notes dir) root)
              (view s dir);
            over_a_check ();
            Alcotest.(check (list string)) what [] (ran_in dir)
          in
          check "denied" false "denied";
          sh dir
            (Format.asprintf
               "git config --unset 'nit.index-command.%s.approved'" (notes dir));
          Alcotest.(check string)
            "unanswered"
            (Format.asprintf "not_allowed %s in %s" (notes dir) root)
            (view s dir);
          over_a_check ();
          Alcotest.(check (list string)) "not run" [] (ran_in dir)))

let another_origin_can_not_view () =
  Server_tests.with_server (fun s ->
      write s.dir Index_command.file {|[index]
	command = make scip
|};
      s.as_ Server_tests.you (fun env ->
          ignore (Core.approve_index_command env ~approved:true));
      sh s.dir "git checkout -q main";
      let path = state_path (head s.dir) in
      let state (_, body) = describe (index_state body) in
      Server_tests.fails 403 "origin_not_allowed"
        (s.call ~headers:[ ("origin", "http://evil.example") ] `POST path);
      Alcotest.(check string)
        "not asked for" "not_followed"
        (state (s.call `GET path));
      Alcotest.(check string)
        "asked for"
        (Format.asprintf "queued %s" (Unix.realpath s.dir))
        (state (s.call `POST path)))

let the_state_has_the_last_line_printed () =
  with_review (fun dir ->
      Code_index_tests.set_command dir
        (Format.asprintf
           "while ! test -e %s; do sleep 0.05; done; echo 1/2 files; while ! \
            test -e %s; do sleep 0.05; done; exit 1"
           (scratch dir "print") (scratch dir "go"));
      serve dir (fun s ->
          let indexing = Format.asprintf "indexing %s" (Unix.realpath dir) in
          let eventually state =
            Cli_tests.eventually state (fun () ->
                String.equal state (served_state s dir))
          in
          eventually indexing;
          write dir ".git/print" "";
          eventually (Format.asprintf "%s: 1/2 files" indexing);
          write dir ".git/go" ""))

let the_last_line_is_fit_to_show () =
  let check what output expected =
    Alcotest.(check (option string)) what expected (Last_line.of_output output)
  in
  check "nothing" "" None;
  check "blank lines" "\n \r\n" None;
  check "a line being written" "one\ntwo" (Some "two");
  check "blank lines after" "one\r\n\n  \n" (Some "one");
  check "a line redrawn" "1/3 files\r2/3 files" (Some "2/3 files");
  check "a line cleared" "2/3 files\r\027[K" (Some "2/3 files");
  check "colours" "\027[1;31mred\027[0m\tline" (Some "red line");
  check "a title and a link"
    "\027]0;title\007a \027]8;;http://x\027\\link\027]8;;\027\\" (Some "a link");
  check "a character set" "\027(Btext" (Some "text");
  check "an escape cut off" "text\027[3" (Some "text");
  check "control characters" "a\bb\000\194\155c" (Some "abc");
  check "not UTF-8" "a\255b" (Some "a\239\191\189b");
  check "a long line"
    (String.concat "" (List.init 300 (fun _ -> "é")))
    (Some (String.concat "" (List.init 200 (fun _ -> "é") @ [ "…" ])))

let tests =
  [
    case "a review's heads are indexed" a_reviews_heads_are_indexed;
    case "only live reviews are indexed" only_live_reviews_are_indexed;
    case "another worktree's branch is indexed"
      another_worktrees_branch_is_indexed;
    case "a worktree without a command uses serve's"
      a_worktree_without_a_command_uses_serves;
    case "a worktree's own command wins" a_worktrees_own_command_wins;
    case "uncommitted changes are waited for" uncommitted_changes_are_waited_for;
    case "a change while indexing is tried again"
      a_change_while_indexing_is_tried_again;
    case "a failed commit isn't tried again" a_failed_commit_is_not_tried_again;
    case "an answer is picked up" an_answer_is_picked_up;
    case "a malformed file is a warning" a_malformed_file_is_a_warning;
    case "the server answers meanwhile" the_server_answers_meanwhile;
    case "a commit without an index says what it waits for"
      a_commit_without_an_index_says_what_it_waits_for;
    case "only a checked out head is queued" only_a_checked_out_head_is_queued;
    case "an unreadable command or answer says so"
      an_unreadable_command_or_answer_says_so;
    case "an indexed commit says so" an_indexed_commit_says_so;
    case "the state follows the command" the_state_follows_the_command;
    case "a viewed commit goes first" a_viewed_commit_goes_first;
    case "a viewed commit doesn't wait for a check"
      a_viewed_commit_does_not_wait_for_a_check;
    case "without a review it is indexed when viewed"
      without_a_review_it_is_indexed_when_viewed;
    case "a failed commit isn't rerun when viewed"
      a_failed_commit_is_not_rerun_when_viewed;
    case "viewing doesn't allow the command" viewing_does_not_allow_the_command;
    case "another origin can't view" another_origin_can_not_view;
    case "the state has the last line printed"
      the_state_has_the_last_line_printed;
    case "the last line is fit to show" the_last_line_is_fit_to_show;
  ]
