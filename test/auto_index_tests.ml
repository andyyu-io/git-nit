open Model
open Types
open Fixtures

(* What [git nit serve] indexes by itself. *)

let serve dir f =
  Cli_tests.with_serve ~browser:Cli_tests.recording_browser [ "--no-open" ] dir
    f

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
let over_a_check () = Unix.sleepf 2.5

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
          sh dir "git worktree add -q .git/other feature";
          Code_index_tests.set_command other (writes_index ~worktree:other dir);
          eventually_indexed ~commit:"feature" dir;
          Alcotest.(check bool) "not main" false (indexed ~commit:"main" dir)))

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
          let asked () = warnings s "run git nit allow" in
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

(* Serves a review whose command starts another process, writes down its id and
   where the index should go, and waits. [f] is given the id. *)
let with_slow_command f =
  with_review (fun dir ->
      Code_index_tests.set_command dir
        (Format.asprintf "sleep 60 & echo $SCIP_OUTDIR > %s; echo $! > %s; wait"
           (scratch dir "out_dir") (scratch dir "pid"));
      serve dir (fun s ->
          Cli_tests.eventually "the command" (fun () ->
              exists dir "pid" && Cli_tests.read (scratch dir "pid") <> "");
          f dir s))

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

let running pid =
  match Unix.kill pid 0 with
  | () -> true
  | exception Unix.Unix_error (ESRCH, _, _) -> false

let stopping_serve_stops_the_command signal () =
  with_slow_command (fun dir s ->
      let read name = String.trim (Cli_tests.read (scratch dir name)) in
      let started = int_of_string (read "pid") in
      Alcotest.(check bool) "running" true (running started);
      Unix.kill s.pid signal;
      Unix.kill s.pid signal;
      Alcotest.(check bool)
        "by the signal" true
        (Cli_tests.reap s.pid = Some (WSIGNALED signal));
      Alcotest.(check bool) "stopped" false (running started);
      Alcotest.(check bool)
        "no directory left" false
        (Sys.file_exists (read "out_dir"));
      Alcotest.(check string) "quiet" "" (Cli_tests.read s.stderr))

let tests =
  let case name f = Alcotest.test_case name `Quick f in
  [
    case "a review's heads are indexed" a_reviews_heads_are_indexed;
    case "only live reviews are indexed" only_live_reviews_are_indexed;
    case "another worktree's branch is indexed"
      another_worktrees_branch_is_indexed;
    case "uncommitted changes are waited for" uncommitted_changes_are_waited_for;
    case "a change while indexing is tried again"
      a_change_while_indexing_is_tried_again;
    case "a failed commit isn't tried again" a_failed_commit_is_not_tried_again;
    case "an answer is picked up" an_answer_is_picked_up;
    case "a malformed file is a warning" a_malformed_file_is_a_warning;
    case "the server answers meanwhile" the_server_answers_meanwhile;
    case "SIGINT stops the command"
      (stopping_serve_stops_the_command Sys.sigint);
    case "SIGTERM stops the command"
      (stopping_serve_stops_the_command Sys.sigterm);
  ]
