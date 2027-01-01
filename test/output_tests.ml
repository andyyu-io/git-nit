open Fixtures
open Cli_tests

let text ?as_ dir args = ok ?as_ dir (args @ [ "-o"; "text" ])

let has what printed part =
  if not (Str_contains.contains printed part) then
    Alcotest.failf "%s: expected %S in:@.%s" what part printed

(* A review by [agent] with a thread by [you] on a.txt's second line. *)
let with_thread ?(body = "why?") f =
  with_repo @@ fun dir ->
  let rid = request ~as_:"agent" dir in
  ignore
    (ok ~as_:"you" dir [ "thread"; "start"; rid; "a.txt"; "2"; "-m"; body ]);
  ignore (ok ~as_:"you" dir [ "draft"; "submit"; rid ]);
  f dir rid

let reviews_as_text () =
  with_repo @@ fun dir ->
  Alcotest.check string "none" {|No reviews.
|}
    (text ~as_:"you" dir [ "review"; "list" ]);
  ignore (request ~as_:"agent" dir);
  Alcotest.check string "one"
    {|#1 Change a
  open
  feature into main, by agent, snapshot 1
  0 open threads, 0 addressed
|}
    (text ~as_:"you" dir [ "review"; "list" ])

let an_agent_is_marked () =
  with_repo @@ fun dir ->
  has "author"
    (text ~as_:"claude" dir [ "review"; "request"; "Change a"; "--agent" ])
    "by claude (agent)"

let a_draft_as_text () =
  with_repo @@ fun dir ->
  let rid = request ~as_:"agent" dir in
  Alcotest.check string "empty" {|Nothing drafted on review 1.
|}
    (text ~as_:"you" dir [ "draft"; "show"; rid ]);
  Alcotest.check string "a thread"
    {|Draft entry 1: start a thread on a.txt:2 (old side)
  > two
  why?
  suggestion:
    > deux
|}
    (text ~as_:"you" dir
       [
         "thread";
         "start";
         rid;
         "a.txt";
         "2";
         "--side";
         "old";
         "-m";
         "why?";
         "--suggestion";
         "deux";
       ])

let a_thread_as_text () =
  with_thread @@ fun dir rid ->
  let start =
    {|Thread 1, open: a.txt:2 on snapshot 1
  > two changed
  you, |}
  in
  let threads () = text ~as_:"you" dir [ "thread"; "list"; rid ] in
  let printed = threads () in
  has "thread" printed start;
  has "its comment" printed {| UTC:
    why?
|};
  has "shown with the review"
    (text ~as_:"you" dir [ "review"; "show"; rid ])
    start;
  write dir "a.txt" {|zero
one
two changed
|};
  sh dir "git commit -q -am down";
  has "moved" (threads ()) "on snapshot 1, now at a.txt:3";
  write dir "a.txt" {|zero
one
two changed again
|};
  sh dir "git commit -q -am again";
  has "modified" (threads ()) "on snapshot 1, modified, now at a.txt:3";
  write dir "a.txt" {|zero
one
|};
  sh dir "git commit -q -am gone";
  has "outdated" (threads ()) "on snapshot 1, outdated"

let changes_as_text () =
  with_thread @@ fun dir rid ->
  Alcotest.check string "drafted"
    {|Draft entry 1: move thread 1 to addressed
  done
|}
    (text ~as_:"agent" dir [ "thread"; "address"; rid; "1"; "-m"; "done" ]);
  has "submitted"
    (text ~as_:"agent" dir [ "draft"; "submit"; rid ])
    "agent commented on snapshot 1, on thread 1";
  has "addressed"
    (text ~as_:"you" dir [ "thread"; "list"; rid ])
    "Thread 1, addressed in snapshot 1: a.txt:2"

let a_conflict_as_text () =
  with_thread @@ fun dir rid ->
  ignore (ok ~as_:"you" dir [ "thread"; "resolve"; rid; "1" ]);
  ignore (ok ~as_:"agent" dir [ "thread"; "address"; rid; "1" ]);
  ignore (ok ~as_:"you" dir [ "draft"; "submit"; rid ]);
  has "conflict"
    (text ~as_:"agent" dir [ "draft"; "submit"; rid ])
    "Thread 1 wasn't moved to addressed: you had moved it to resolved"

let events_as_text () =
  with_thread @@ fun dir rid ->
  sh dir "git commit -q --allow-empty -m more";
  ignore (ok ~as_:"you" dir [ "thread"; "resolve"; rid; "1" ]);
  ignore
    (ok ~as_:"you" dir
       [ "draft"; "submit"; rid; "--verdict"; "approve"; "-m"; "Thanks" ]);
  ignore (ok ~as_:"you" dir [ "review"; "close"; rid; "--cancelled" ]);
  let printed = text ~as_:"agent" dir [ "review"; "watch"; rid; "--once" ] in
  has "comment" printed "#1 you commented on thread 1, ";
  has "its text" printed "  why?";
  has "resolved" printed "#1 you resolved thread 1, ";
  has "review comment" printed "#1 you commented on the review, ";
  has "its text" printed "  Thanks";
  has "verdict" printed "#1 you approved, ";
  has "closed" printed "#1 you closed the review as cancelled, "

let the_index_command_as_text () =
  with_repo @@ fun dir ->
  write dir ".git-nit" {|[index]
	command = make scip
|};
  let answer command = text ~as_:"you" dir [ "index"; command ] in
  let shows name expected =
    Alcotest.check string name expected (answer "show")
  in
  shows "unanswered"
    {|make scip
Set in .git-nit, not allowed yet; run `git nit index allow` to let it run
|};
  Alcotest.check string "allow" {|Allowed: make scip
|} (answer "allow");
  shows "allowed" {|make scip
Set in .git-nit, allowed
|};
  Alcotest.check string "deny" {|Denied: make scip
|} (answer "deny");
  shows "denied"
    {|make scip
Set in .git-nit, denied; run `git nit index allow` to let it run
|};
  sh dir "rm .git-nit && git config nit.index-command 'make mine'";
  shows "in git config" {|make mine
Set as nit.index-command in git config
|}

let control_characters_are_replaced () =
  with_thread ~body:"\027[31mred\tline\r" @@ fun dir rid ->
  let printed = text ~as_:"you" dir [ "thread"; "list"; rid ] in
  has "replaced" printed "?[31mred\tline";
  Alcotest.(check bool) "no escape" false (String.contains printed '\027')

type streams = { out : string; err : string; status : Unix.process_status }

let streams dir args =
  let out, stdin, err =
    Unix.open_process_args_full exe
      (Array.of_list (exe :: args))
      (Array.append
         [| "GIT_NIT_AUTHOR=you"; Format.asprintf "GIT_DIR=%s/.git" dir |]
         (Unix.environment ()))
  in
  let printed = In_channel.input_all out in
  let errors = In_channel.input_all err in
  let status = Unix.close_process_full (out, stdin, err) in
  { out = printed; err = errors; status }

let a_failure_as_text () =
  with_repo @@ fun dir ->
  let { out; err; status } =
    streams dir [ "review"; "show"; "99"; "-o"; "text" ]
  in
  Alcotest.check string "stdout" "" out;
  Alcotest.check string "stderr" {|git-nit: no review 99
|} err;
  Alcotest.(check bool) "exit code" true (status = WEXITED 1)

let a_shell_never_evaluates_a_failure () =
  with_repo @@ fun dir ->
  let { out; err; status } = streams dir [ "index"; "setup" ] in
  Alcotest.check string "stdout" "" out;
  has "stderr" err "found no project";
  Alcotest.(check bool) "exit code" true (status = WEXITED 1)

external open_pty : unit -> Unix.file_descr * string = "git_nit_test_open_pty"

(* What is written to a terminal until every program has closed it, which Linux
   reports as EIO. *)
let read_terminal master =
  let chunk = Bytes.create 4096 in
  let text = Buffer.create 4096 in
  let rec go () =
    match Unix.read master chunk 0 (Bytes.length chunk) with
    | 0 | (exception Unix.Unix_error (EIO, _, _)) -> ()
    | n ->
        Buffer.add_subbytes text chunk 0 n;
        go ()
    | exception Unix.Unix_error (EINTR, _, _) -> go ()
  in
  go ();
  String.concat "" (String.split_on_char '\r' (Buffer.contents text))

(* What the CLI prints in [dir] with a terminal as its stdout, and as its stderr
   too with [~errors:true]. *)
let on_a_terminal ?(errors = false) dir args =
  let master, slave = open_pty () in
  let terminal = Unix.openfile slave [ O_RDWR; O_NOCTTY; O_CLOEXEC ] 0 in
  let command =
    Format.asprintf "cd %s && exec %s %s" (Filename.quote dir)
      (Filename.quote exe)
      (String.concat " " (List.map Filename.quote args))
  in
  let pid =
    Unix.create_process "/bin/sh"
      [| "/bin/sh"; "-c"; command |]
      Unix.stdin terminal
      (if errors then terminal else Unix.stderr)
  in
  Unix.close terminal;
  Fun.protect
    ~finally:(fun () ->
      Unix.close master;
      reap pid)
    (fun () -> read_terminal master)

let a_terminal_gets_text () =
  with_repo @@ fun dir ->
  let list = [ "review"; "list"; "--as"; "you" ] in
  Alcotest.check string "by default" {|No reviews.
|} (on_a_terminal dir list);
  Alcotest.check string "asked for JSON" {|[]
|}
    (on_a_terminal dir (list @ [ "-o"; "json" ]));
  Alcotest.check string "not a terminal" {|[]
|} (ok dir list)

let setup_says_that_it_sets_nothing () =
  with_repo @@ fun dir ->
  write dir "go.mod" "";
  sh dir "git add go.mod";
  let setup = [ "index"; "setup"; "--as"; "you" ] in
  let command =
    {|git config nit.index-command 'scip-go --output $SCIP_OUTDIR/go.scip'
|}
  in
  Alcotest.check string "on a terminal"
    (command
   ^ {|git-nit: nothing is set yet; to set it, run `git nit index setup --apply`
|}
    )
    (on_a_terminal ~errors:true dir setup);
  let { out; err; status = _ } = streams dir [ "index"; "setup" ] in
  Alcotest.check string "to a shell" command out;
  Alcotest.check string "no note" "" err

let tests =
  [
    case "reviews" reviews_as_text;
    case "an agent is marked" an_agent_is_marked;
    case "a draft" a_draft_as_text;
    case "a thread" a_thread_as_text;
    case "changes to a thread" changes_as_text;
    case "a conflict" a_conflict_as_text;
    case "events" events_as_text;
    case "the index command's answer" the_index_command_as_text;
    case "control characters are replaced" control_characters_are_replaced;
    case "a failure goes to stderr" a_failure_as_text;
    case "a shell never evaluates a failure" a_shell_never_evaluates_a_failure;
    case "a terminal gets text" a_terminal_gets_text;
    case "index setup says that it sets nothing" setup_says_that_it_sets_nothing;
  ]
