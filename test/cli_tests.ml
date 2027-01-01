open Model
open Types
open Fixtures

let exe = Filename.concat (Sys.getcwd ()) "../bin/main.exe"

type result = { code : int; out : string }

(* Run the CLI in [dir], as [as_] if given, else with no name in the
   environment, with [env]'s variables and [stdin] on stdin. *)
let cli ?as_ ?(env = []) ?(stdin = "") dir args =
  let input = Filename.temp_file "git-nit-cli" ".in" in
  Out_channel.with_open_text input (fun oc -> output_string oc stdin);
  let file = Filename.temp_file "git-nit-cli" ".out" in
  let vars =
    (match as_ with Some a -> [ ("GIT_NIT_AUTHOR", a) ] | None -> []) @ env
  in
  let assignments =
    String.concat " "
      (List.map
         (fun (k, v) -> Format.asprintf "%s=%s" k (Filename.quote v))
         vars)
  in
  let command =
    Format.asprintf
      "cd %s && env -u GIT_NIT_AUTHOR -u GIT_NIT_AGENT \
       GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 %s %s %s < %s > %s \
       2>&1"
      (Filename.quote dir) assignments (Filename.quote exe)
      (String.concat " " (List.map Filename.quote args))
      (Filename.quote input) (Filename.quote file)
  in
  let code = Sys.command command in
  Sys.remove input;
  let out = In_channel.with_open_text file In_channel.input_all in
  Sys.remove file;
  { code; out }

let ok ?as_ ?env ?stdin dir args =
  let r = cli ?as_ ?env ?stdin dir args in
  if r.code <> 0 then
    Alcotest.failf "git-nit %s exited %d: %s" (String.concat " " args) r.code
      r.out;
  r.out

let failure ?as_ ?env dir args =
  let r = cli ?as_ ?env dir args in
  Alcotest.(check int) "exit code" 1 r.code;
  match Yojson.Safe.from_string r.out with
  | `Assoc fields -> fields
  | _ -> Alcotest.failf "expected a JSON object, got %s" r.out

(* Run the CLI in [dir] with its stdout a pipe that nobody reads any more. *)
let into_closed_pipe dir args =
  let file = Filename.temp_file "git-nit-cli" ".out" in
  let command =
    Format.asprintf
      "cd %s && { sleep 0.1; GIT_CONFIG_GLOBAL=/dev/null GIT_NIT_AUTHOR=you %s \
       %s 2> %s; echo $? >> %s; } | true"
      (Filename.quote dir) (Filename.quote exe)
      (String.concat " " (List.map Filename.quote args))
      (Filename.quote file) (Filename.quote file)
  in
  ignore (Sys.command command : int);
  let printed = In_channel.with_open_text file In_channel.input_all in
  Sys.remove file;
  printed

let string = Alcotest.string
let int = Alcotest.int

let request ?as_ dir =
  let review =
    Api_j.review_of_string (ok ?as_ dir [ "review"; "request"; "Change a" ])
  in
  Review_id.to_string review.id

let the_review_loop () =
  with_repo @@ fun dir ->
  let rid = request ~as_:"agent" dir in
  let entry =
    Api_j.draft_entry_of_string
      (ok ~as_:"you" dir [ "thread"; "start"; rid; "a.txt"; "2"; "-m"; "why?" ])
  in
  Alcotest.check int "drafted on snapshot 1" 1
    (Snapshot_no.to_int entry.snapshot);
  let submitted =
    Api_j.submitted_of_string (ok ~as_:"you" dir [ "draft"; "submit"; rid ])
  in
  Alcotest.check int "no conflicts" 0 (List.length submitted.conflicts);
  (match
     String.split_on_char '\n'
       (String.trim (ok ~as_:"agent" dir [ "review"; "watch"; rid; "--once" ]))
   with
  | [ line ] -> (
      match Api_j.watch_event_of_string line with
      | `Comment e -> Alcotest.check string "comment" "why?" e.comment.body
      | `Snapshot _ | `Addressed _ | `Resolved _ | `Reopened _
      | `Review_comment _ | `Approved _ | `Changes_requested _ | `Closed _ ->
          Alcotest.fail "expected a comment")
  | lines -> Alcotest.failf "expected one event, got %d" (List.length lines));
  ignore (ok ~as_:"agent" dir [ "thread"; "address"; rid; "1"; "-m"; "done" ]);
  ignore (ok ~as_:"agent" dir [ "draft"; "submit"; rid ]);
  let addressed =
    Yojson.Safe.Util.to_list
      (Yojson.Safe.from_string
         (ok ~as_:"you" dir [ "thread"; "list"; rid; "--state"; "addressed" ]))
  in
  Alcotest.check int "one addressed thread" 1 (List.length addressed);
  let detail =
    Api_j.review_detail_of_string (ok ~as_:"you" dir [ "review"; "show"; rid ])
  in
  Alcotest.check int "two batches" 2 (List.length detail.batches)

let show_says_who_closed () =
  with_repo @@ fun dir ->
  let rid = request ~as_:"agent" dir in
  ignore (ok ~as_:"you" dir [ "review"; "close"; rid; "--cancelled" ]);
  let detail =
    Api_j.review_detail_of_string
      (ok ~as_:"agent" dir [ "review"; "show"; rid ])
  in
  Alcotest.(check (option string))
    "closed by" (Some "you")
    (Option.map
       (fun (c : closure) -> Author.to_string c.by.name)
       (Review_state.closure detail.state))

let closing_says_how () =
  with_repo @@ fun dir ->
  let rid = request ~as_:"agent" dir in
  ignore (ok ~as_:"you" dir [ "draft"; "submit"; rid; "--verdict"; "approve" ]);
  let r = cli ~as_:"agent" dir [ "review"; "close"; rid ] in
  Alcotest.check int "usage error" 124 r.code;
  Alcotest.(check bool)
    "says what to give" true
    (Str_contains.contains r.out "give --merged or --cancelled");
  let both =
    cli ~as_:"agent" dir [ "review"; "close"; rid; "--merged"; "--cancelled" ]
  in
  Alcotest.check int "not both" 124 both.code;
  ignore (ok ~as_:"agent" dir [ "review"; "close"; rid; "--merged" ]);
  let listed args =
    Yojson.Safe.from_string (ok ~as_:"you" dir ([ "review"; "list" ] @ args))
    |> Yojson.Safe.Util.to_list |> List.length
  in
  Alcotest.check int "merged and approved" 1
    (listed [ "--state"; "merged"; "--decision"; "approved" ]);
  Alcotest.check int "not open" 0 (listed [ "--state"; "open" ])

let editing_a_review () =
  with_repo @@ fun dir ->
  let rid = request ~as_:"agent" dir in
  let edited =
    Api_j.review_of_string
      (ok ~as_:"agent" dir [ "review"; "edit"; rid; "-m"; "Why" ])
  in
  let title = edited.title in
  Alcotest.check string "body" "Why" edited.body;
  let edit args =
    Api_j.review_of_string
      (ok ~as_:"agent" dir ([ "review"; "edit"; rid ] @ args))
  in
  let edited = edit [ "--title"; "New" ] in
  Alcotest.(check bool) "the title was another" false (title = "New");
  Alcotest.check string "title" "New" edited.title;
  Alcotest.check string "body kept" "Why" edited.body;
  let edited = edit [ "-m"; "Because" ] in
  Alcotest.check string "title kept" "New" edited.title;
  let edited = edit [ "--title"; "Newer"; "-m"; "Both" ] in
  Alcotest.check string "both, the title" "Newer" edited.title;
  Alcotest.check string "both, the body" "Both" edited.body;
  let f = failure ~as_:"you" dir [ "review"; "edit"; rid; "--title"; "No" ] in
  Alcotest.check string "action" {|"edit_review"|} (field "action" f);
  sh dir "git branch other main";
  let edited = edit [ "--base"; "other" ] in
  Alcotest.check string "base" "other" edited.base;
  Alcotest.check string "title kept with the base" "Newer" edited.title;
  let r = cli ~as_:"agent" dir [ "review"; "edit"; rid ] in
  Alcotest.check int "without a change" 124 r.code

let a_range_of_lines () =
  with_repo @@ fun dir ->
  let rid = request ~as_:"agent" dir in
  let entry =
    Api_j.draft_entry_of_string
      (ok ~as_:"you" dir
         [ "thread"; "start"; rid; "a.txt"; "1-2"; "-m"; "why?" ])
  in
  match entry.action with
  | `Start_thread s ->
      Alcotest.check string "quoted" {|one
two changed|} s.quoted
  | `Reply _ | `Set_state _ -> Alcotest.fail "expected a new thread"

let a_path_can_be_written_another_way () =
  with_repo @@ fun dir ->
  let rid = request ~as_:"agent" dir in
  let entry =
    Api_j.draft_entry_of_string
      (ok ~as_:"you" dir
         [ "thread"; "start"; rid; "./a.txt"; "1"; "-m"; "why?" ])
  in
  match entry.action with
  | `Start_thread s ->
      Alcotest.check string "path" "a.txt" (Path.to_string s.path)
  | `Reply _ | `Set_state _ -> Alcotest.fail "expected a new thread"

let a_closed_pipe_ends_it_quietly () =
  with_repo @@ fun dir ->
  let check name args =
    Alcotest.check string name "141\n" (into_closed_pipe dir args)
  in
  check "a result" [ "review"; "list" ];
  check "an error" [ "review"; "show"; "9" ];
  check "the version" [ "version" ]

let editing_a_draft_entry () =
  with_repo @@ fun dir ->
  let rid = request ~as_:"agent" dir in
  let drafted args = Api_j.draft_entry_of_string (ok ~as_:"you" dir args) in
  let e = drafted [ "thread"; "start"; rid; "a.txt"; "2"; "-m"; "wyh?" ] in
  let entry = Draft_entry_id.to_string e.id in
  match (drafted [ "draft"; "edit"; rid; entry; "-m"; "why?" ]).action with
  | `Start_thread s -> Alcotest.check string "body" "why?" s.body
  | `Reply _ | `Set_state _ -> Alcotest.fail "expected a new thread"

let lines_that_are_not_numbers_from_1_fail () =
  with_repo @@ fun dir ->
  let rid = request ~as_:"agent" dir in
  List.iter
    (fun lines ->
      let r =
        cli ~as_:"you" dir [ "thread"; "start"; rid; "a.txt"; lines; "-m"; "x" ]
      in
      Alcotest.check int lines 124 r.code)
    [ "two"; "0"; "0-1" ]

let watch_takes_a_filter () =
  with_repo @@ fun dir ->
  let rid = request ~as_:"agent" dir in
  ignore (ok ~as_:"you" dir [ "draft"; "submit"; rid; "-m"; "Looking" ]);
  ignore (ok ~as_:"you" dir [ "review"; "close"; rid; "--cancelled" ]);
  let watch ?(flag = "--filter") filter =
    cli ~as_:"agent" dir [ "review"; "watch"; rid; flag; filter ]
  in
  let r = watch ".kind ==" in
  Alcotest.check int "usage error" 124 r.code;
  Alcotest.(check bool)
    "says why" true
    (Str_contains.contains r.out "Problem parsing");
  let r = watch {|.knd == "review_comment"|} in
  Alcotest.check int "fails on an event" 1 r.code;
  let failure = Yojson.Safe.from_string r.out in
  Alcotest.(check string)
    "error" "event_filter_failed"
    Yojson.Safe.Util.(to_string (member "error" failure));
  let r = watch ~flag:"-F" {|.kind != "review_comment"|} in
  Alcotest.check int "watches" 0 r.code;
  match String.split_on_char '\n' (String.trim r.out) with
  | [ line ] -> (
      match Api_j.watch_event_of_string line with
      | `Closed _ -> ()
      | `Snapshot _ | `Comment _ | `Addressed _ | `Resolved _ | `Reopened _
      | `Review_comment _ | `Approved _ | `Changes_requested _ ->
          Alcotest.fail "expected the closing")
  | lines -> Alcotest.failf "expected one event, got %d" (List.length lines)

let an_error_is_json_with_its_facts () =
  with_repo @@ fun dir ->
  let rid = request ~as_:"agent" dir in
  ignore
    (ok ~as_:"you" dir [ "thread"; "start"; rid; "a.txt"; "2"; "-m"; "why?" ]);
  ignore (ok ~as_:"you" dir [ "draft"; "submit"; rid ]);
  let f = failure ~as_:"agent" dir [ "thread"; "resolve"; rid; "1" ] in
  Alcotest.check string "error" {|"reviewer_only"|} (field "error" f);
  Alcotest.check string "action" {|"resolve_thread"|} (field "action" f);
  Alcotest.check string "message" {|"only a reviewer may resolve a thread"|}
    (field "message" f)

let an_unknown_review_names_it () =
  with_repo @@ fun dir ->
  let f = failure ~as_:"you" dir [ "review"; "show"; "99" ] in
  Alcotest.check string "error" {|"review_not_found"|} (field "error" f);
  Alcotest.check string "review" "99" (field "review" f)

let one_thread_is_shown () =
  with_repo @@ fun dir ->
  let rid = request ~as_:"agent" dir in
  List.iter
    (fun body ->
      ignore
        (ok ~as_:"you" dir [ "thread"; "start"; rid; "a.txt"; "2"; "-m"; body ]))
    [ "why?"; "and this?" ];
  ignore (ok ~as_:"you" dir [ "draft"; "submit"; rid ]);
  let show n = [ "thread"; "show"; rid; n ] in
  let shown = Api_j.thread_of_string (ok ~as_:"agent" dir (show "2")) in
  Alcotest.(check (list string))
    "its comments" [ "and this?" ]
    (List.map (fun (c : comment) -> c.body) shown.comments);
  Alcotest.(check bool)
    "as text" true
    (Str_contains.contains
       (ok ~as_:"agent" dir (show "2" @ [ "-o"; "text" ]))
       "Thread 2, open: a.txt:2");
  let f = failure ~as_:"agent" dir (show "3") in
  Alcotest.check string "error" {|"thread_not_found"|} (field "error" f)

let the_name_comes_from_git_config () =
  with_repo @@ fun dir ->
  sh dir "git config user.name Dana";
  let review =
    Api_j.review_of_string (ok dir [ "review"; "request"; "Change a" ])
  in
  Alcotest.check string "author" "Dana" (Author.to_string review.author.name)

let no_name_fails () =
  with_repo @@ fun dir ->
  let f = failure dir [ "review"; "list" ] in
  Alcotest.check string "error" {|"no_author"|} (field "error" f)

let an_agent_needs_a_name ?env args () =
  with_repo @@ fun dir ->
  sh dir "git config user.name Dana";
  let f = failure ?env dir args in
  Alcotest.check string "error" {|"agent_needs_name"|} (field "error" f)

let an_agent_named_by_the_environment () =
  with_repo @@ fun dir ->
  sh dir "git config user.name Dana";
  let review =
    Api_j.review_of_string
      (ok
         ~env:[ ("GIT_NIT_AUTHOR", "claude"); ("GIT_NIT_AGENT", "1") ]
         dir
         [ "review"; "request"; "Change a" ])
  in
  Alcotest.check string "author" "claude" (Author.to_string review.author.name);
  Alcotest.check string "kind" "agent"
    (Author_kind.to_string review.author.kind)

let kind_of_requester ?env args dir =
  let review = Api_j.review_of_string (ok ~as_:"claude" ?env dir args) in
  Author_kind.to_string review.author.kind

let agent_says_so () =
  with_repo @@ fun dir ->
  Alcotest.check string "--agent" "agent"
    (kind_of_requester [ "review"; "request"; "Change a"; "--agent" ] dir)

let the_environment_says_agent () =
  with_repo @@ fun dir ->
  Alcotest.check string "GIT_NIT_AGENT=1" "agent"
    (kind_of_requester
       ~env:[ ("GIT_NIT_AGENT", "1") ]
       [ "review"; "request"; "Change a" ]
       dir)

let a_person_by_default () =
  with_repo @@ fun dir ->
  Alcotest.check string "no flag" "person"
    (kind_of_requester [ "review"; "request"; "Change a" ] dir)

let a_name_keeps_its_kind () =
  with_repo @@ fun dir ->
  let rid = request ~as_:"claude" dir in
  let f =
    failure ~as_:"claude" dir
      [ "thread"; "start"; rid; "a.txt"; "2"; "-m"; "x"; "--agent" ]
  in
  Alcotest.check string "error" {|"author_kind_mismatch"|} (field "error" f);
  Alcotest.check string "acted as" {|"person"|} (field "acted_as" f);
  Alcotest.check string "claimed" {|"agent"|} (field "claimed" f)

let reviews_are_listed_in_order () =
  with_repo @@ fun dir ->
  ignore (request ~as_:"claude" dir);
  sh dir "git checkout -q -b other";
  ignore (request ~as_:"claude" dir);
  let listed args =
    ok ~as_:"you" dir ("review" :: "list" :: args)
    |> Yojson.Safe.from_string |> Yojson.Safe.Util.to_list
    |> List.map (fun review -> Yojson.Safe.Util.(to_int (member "id" review)))
  in
  let ints = Alcotest.(list int) in
  Alcotest.check ints "all, newest first" [ 2; 1 ] (listed []);
  Alcotest.check ints "oldest first" [ 1; 2 ] (listed [ "--direction"; "asc" ]);
  Alcotest.check ints "the last updated" [ 2 ]
    (listed [ "--sort"; "updated"; "--limit"; "1" ]);
  let r = cli ~as_:"you" dir [ "review"; "list"; "--limit"; "0" ] in
  Alcotest.check int "a limit of none" 124 r.code

let a_bad_agent_variable_fails () =
  with_repo @@ fun dir ->
  let r =
    cli ~as_:"claude"
      ~env:[ ("GIT_NIT_AGENT", "maybe") ]
      dir [ "review"; "list" ]
  in
  Alcotest.check int "usage error" 124 r.code

let a_bad_index_poll_fails () =
  with_repo @@ fun dir ->
  List.iter
    (fun seconds ->
      let r =
        cli ~as_:"you" dir
          [ "serve"; Format.asprintf "--index-poll=%s" seconds ]
      in
      Alcotest.check int seconds 124 r.code;
      if not (Str_contains.contains r.out "isn't a number of seconds") then
        Alcotest.failf "expected why in %s" r.out)
    [ "0"; "-1"; "nan"; "inf"; "soon" ]

let serve_refuses_bad_keys () =
  with_repo @@ fun dir ->
  Fixtures.sh dir "git config nit.keys.help hyper+h";
  let f = failure ~as_:"you" dir [ "serve" ] in
  Alcotest.check string "error" {|"invalid_key"|} (field "error" f);
  Alcotest.check string "action" {|"help"|} (field "action" f);
  Alcotest.check string "problem" {|"unknown_modifier"|} (field "problem" f)

let serve_refuses_an_unknown_theme () =
  with_repo @@ fun dir ->
  Fixtures.sh dir "git config nit.theme.dark solarised";
  let f = failure ~as_:"you" dir [ "serve" ] in
  Alcotest.check string "error" {|"unknown_theme"|} (field "error" f);
  Alcotest.check string "setting" {|"nit.theme.dark"|} (field "setting" f);
  Alcotest.check string "value" {|"solarised"|} (field "value" f)

let serve_refuses_an_invalid_colour () =
  with_repo @@ fun dir ->
  Fixtures.sh dir
    "git config nit.theme.mine.base github-dark && git config \
     nit.theme.mine.text red";
  let f = failure ~as_:"you" dir [ "serve" ] in
  Alcotest.check string "error" {|"invalid_colour"|} (field "error" f);
  Alcotest.check string "setting" {|"nit.theme.mine.text"|} (field "setting" f);
  Alcotest.check string "value" {|"red"|} (field "value" f)

let man_page name =
  In_channel.with_open_text
    (Filename.concat (Sys.getcwd ()) (Format.asprintf "../bin/man1/%s.1" name))
    In_channel.input_all

let man_pages_are_the_help () =
  let here = Sys.getcwd () in
  Alcotest.check string "git-nit"
    (ok here [ "--help=groff" ])
    (man_page "git-nit");
  Alcotest.check string "git-nit-review-request"
    (ok here [ "review"; "request"; "--help=groff" ])
    (man_page "git-nit-review-request")

type serving = {
  url : string;  (** The URL it printed. *)
  opened : string;  (** Where the fake browser writes the URL it was given. *)
  stderr : string;  (** The file its stderr goes to. *)
  pid : int;
}

(* A fake browser, installed as both open and xdg-open, that writes the URL it
   is given to [opened]. *)
let recording_browser opened =
  Format.asprintf {|#!/bin/sh
printf %%s "$1" > %s.part && mv %s.part %s
|}
    opened opened opened

let failing_browser _ = {|#!/bin/sh
exit 1
|}

(* Waits for [pid] to exit, through the test's other signals. *)
let rec reap pid =
  match Unix.waitpid [] pid with
  | _ -> ()
  | exception Unix.Unix_error (EINTR, _, _) -> reap pid

(* Runs [git nit serve] with [args] in [dir], as [you], with [browser] first
   on the PATH, until [f] returns. *)
let with_serve ~browser args dir f =
  let bin = Filename.temp_dir "git-nit-browser" "" in
  let opened = Filename.concat bin "opened" in
  let stderr = Filename.concat bin "stderr" in
  List.iter
    (fun name ->
      write bin name (browser opened);
      Unix.chmod (Filename.concat bin name) 0o755)
    [ "open"; "xdg-open" ];
  let command =
    Format.asprintf
      "cd %s && exec env -u GIT_NIT_AGENT GIT_NIT_AUTHOR=you \
       GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 PATH=%s %s serve %s \
       2> %s"
      (Filename.quote dir)
      (Filename.quote (Format.asprintf "%s:%s" bin (Sys.getenv "PATH")))
      (Filename.quote exe)
      (String.concat " " (List.map Filename.quote args))
      (Filename.quote stderr)
  in
  let out_r, out_w = Unix.pipe ~cloexec:true () in
  let pid =
    Unix.create_process "/bin/sh"
      [| "/bin/sh"; "-c"; command |]
      Unix.stdin out_w Unix.stderr
  in
  Unix.close out_w;
  let ic = Unix.in_channel_of_descr out_r in
  Fun.protect ~finally:(fun () ->
      Unix.kill pid Sys.sigterm;
      reap pid;
      close_in ic;
      ignore (Sys.command (Format.asprintf "rm -rf %s" (Filename.quote bin))))
  @@ fun () ->
  let served = Api_j.serving_of_string (input_line ic) in
  f { url = served.url; opened; stderr; pid }

(* Waits up to 5 s for [ready]. *)
let eventually what ready =
  let rec go n =
    if ready () then ()
    else if n = 0 then Alcotest.failf "timed out waiting for %s" what
    else (
      Unix.sleepf 0.05;
      go (n - 1))
  in
  go 100

let read path = In_channel.with_open_text path In_channel.input_all
let still_running pid = fst (Unix.waitpid [ WNOHANG ] pid) = 0

let serve_opens_the_browser () =
  with_repo @@ fun dir ->
  with_serve ~browser:recording_browser [] dir @@ fun s ->
  eventually "the browser" (fun () -> Sys.file_exists s.opened);
  Alcotest.check string "opened at its URL" s.url (read s.opened)

let no_open_leaves_the_browser () =
  with_repo @@ fun dir ->
  with_serve ~browser:recording_browser [ "--no-open" ] dir @@ fun s ->
  Unix.sleepf 0.5;
  Alcotest.(check bool) "not opened" false (Sys.file_exists s.opened);
  Alcotest.(check bool) "serving" true (still_running s.pid)

let a_browser_that_fails_is_a_warning () =
  with_repo @@ fun dir ->
  with_serve ~browser:failing_browser [] dir @@ fun s ->
  eventually "a warning" (fun () ->
      Str_contains.contains (read s.stderr) "couldn't open the browser");
  Alcotest.(check bool) "serving" true (still_running s.pid)

let serve_warns_until_the_index_command_is_answered () =
  with_repo @@ fun dir ->
  write dir ".git-nit" {|[index]
	command = make scip
|};
  let warns () =
    with_serve ~browser:recording_browser [ "--no-open" ] dir @@ fun s ->
    Str_contains.contains (read s.stderr) "`make scip`"
  in
  let check = Alcotest.(check bool) in
  check "unanswered" true (warns ());
  Alcotest.check string "allow" {|{"command":"make scip","approved":true}|}
    (String.trim (ok ~as_:"you" dir [ "index"; "allow" ]));
  check "allowed" false (warns ());
  Alcotest.check string "deny" {|{"command":"make scip","approved":false}|}
    (String.trim (ok ~as_:"you" dir [ "index"; "deny" ]));
  check "denied" false (warns ())

let index_show_says_where_the_command_is_set () =
  with_repo @@ fun dir ->
  let show () = String.trim (ok ~as_:"you" dir [ "index"; "show" ]) in
  sh dir "git config nit.index-command 'make mine'";
  Alcotest.check string "git config"
    {|{"command":"make mine","set_in":"git config","permission":"allowed"}|}
    (show ());
  write dir ".git-nit" {|[index]
	command = make scip
|};
  Alcotest.check string ".git-nit"
    {|{"command":"make scip","set_in":".git-nit","permission":"unanswered"}|}
    (show ())

let port_of url =
  match Uri.port (Uri.of_string url) with
  | Some p -> p
  | None -> Alcotest.failf "no port in %s" url

let stored_port dir = git_out dir [ "config"; "--local"; "nit.port" ]

(* A socket listening on a free port of 127.0.0.1, closed after [f]. *)
let with_listener f =
  let socket = Unix.socket PF_INET SOCK_STREAM 0 in
  Fun.protect ~finally:(fun () -> Unix.close socket) @@ fun () ->
  Unix.bind socket (ADDR_INET (Unix.inet_addr_loopback, 0));
  Unix.listen socket 1;
  match Unix.getsockname socket with
  | ADDR_INET (_, port) -> f port
  | ADDR_UNIX _ -> Alcotest.fail "expected a TCP socket"

let free_port () = with_listener Fun.id

let serve_quietly args dir f =
  with_serve ~browser:recording_browser ("--no-open" :: args) dir f

let serve_stores_the_port_it_picks () =
  with_repo @@ fun dir ->
  serve_quietly [] dir @@ fun s ->
  Alcotest.check string "nit.port"
    (string_of_int (port_of s.url))
    (stored_port dir)

let serve_reuses_the_stored_port () =
  with_repo @@ fun dir ->
  let port = free_port () in
  sh dir (Format.asprintf "git config --local nit.port %d" port);
  serve_quietly [] dir @@ fun s ->
  Alcotest.check int "port" port (port_of s.url)

let the_port_flag_wins () =
  with_repo @@ fun dir ->
  let stored = free_port () in
  let given = free_port () in
  sh dir (Format.asprintf "git config --local nit.port %d" stored);
  serve_quietly [ "--port"; string_of_int given ] dir @@ fun s ->
  Alcotest.check int "port" given (port_of s.url);
  Alcotest.check string "nit.port unchanged" (string_of_int stored)
    (stored_port dir)

let a_stored_port_in_use_fails () =
  with_repo @@ fun dir ->
  with_listener @@ fun port ->
  sh dir (Format.asprintf "git config --local nit.port %d" port);
  let f = failure ~as_:"you" dir [ "serve"; "--no-open" ] in
  Alcotest.check string "error" {|"port_in_use"|} (field "error" f);
  Alcotest.check string "port" (string_of_int port) (field "port" f)

let a_second_serve_shows_the_first () =
  with_repo @@ fun dir ->
  serve_quietly [] dir @@ fun first ->
  let second =
    Api_j.serving_of_string (ok ~as_:"you" dir [ "serve"; "--no-open" ])
  in
  Alcotest.check string "its URL" first.url second.url;
  Alcotest.(check bool) "still serving" true (still_running first.pid)

let a_serve_from_another_worktree_shows_the_first () =
  with_repo @@ fun dir ->
  let worktree = Filename.concat dir "worktree" in
  sh dir (Format.asprintf "git worktree add -q %s main" worktree);
  serve_quietly [] dir @@ fun first ->
  let second =
    Api_j.serving_of_string (ok ~as_:"you" worktree [ "serve"; "--no-open" ])
  in
  Alcotest.check string "its URL" first.url second.url

let a_second_serve_opens_the_browser () =
  with_repo @@ fun dir ->
  serve_quietly [] dir @@ fun first ->
  with_serve ~browser:recording_browser [] dir @@ fun second ->
  Alcotest.check string "its URL" first.url second.url;
  eventually "the browser" (fun () -> Sys.file_exists second.opened);
  Alcotest.check string "opened at its URL" first.url (read second.opened)

let another_repositorys_serve_is_in_use () =
  with_repo @@ fun other ->
  serve_quietly [] other @@ fun s ->
  with_repo @@ fun dir ->
  let port = port_of s.url in
  sh dir (Format.asprintf "git config --local nit.port %d" port);
  let f = failure ~as_:"you" dir [ "serve"; "--no-open" ] in
  Alcotest.check string "error" {|"port_in_use"|} (field "error" f);
  Alcotest.check string "port" (string_of_int port) (field "port" f)

(* A listener on a free port of 127.0.0.1 that answers one connection with
   [reply] and closes it. *)
let with_answering_listener reply f =
  let socket = Unix.socket PF_INET SOCK_STREAM 0 in
  Fun.protect ~finally:(fun () -> Unix.close socket) @@ fun () ->
  Unix.bind socket (ADDR_INET (Unix.inet_addr_loopback, 0));
  Unix.listen socket 1;
  let answer () =
    let conn, _ = Unix.accept socket in
    ignore (Unix.write_substring conn reply 0 (String.length reply));
    Unix.close conn
  in
  let answering = Thread.create answer () in
  match Unix.getsockname socket with
  | ADDR_INET (_, port) ->
      f port;
      Thread.join answering
  | ADDR_UNIX _ -> Alcotest.fail "expected a TCP socket"

let a_port_held_by_something_else_fails reply () =
  with_repo @@ fun dir ->
  with_answering_listener reply @@ fun port ->
  sh dir (Format.asprintf "git config --local nit.port %d" port);
  let f = failure ~as_:"you" dir [ "serve"; "--no-open" ] in
  Alcotest.check string "error" {|"port_in_use"|} (field "error" f)

let a_stored_port_that_is_not_a_port_fails () =
  with_repo @@ fun dir ->
  sh dir "git config --local nit.port 70000";
  let f = failure ~as_:"you" dir [ "serve"; "--no-open" ] in
  Alcotest.check string "error" {|"invalid_port"|} (field "error" f);
  Alcotest.check string "value" {|"70000"|} (field "value" f)

let a_port_flag_that_is_not_a_port_fails () =
  with_repo @@ fun dir ->
  let r = cli ~as_:"you" dir [ "serve"; "--no-open"; "--port"; "0" ] in
  Alcotest.check int "usage error" 124 r.code

(* What git describe prints for this checkout, which dune test builds the
   binary from. *)
let described () =
  let ic = Unix.open_process_in "git describe --always --dirty --abbrev=40" in
  let rev = In_channel.input_all ic in
  match Unix.close_process_in ic with
  | WEXITED 0 -> rev
  | _ -> Alcotest.fail "git describe failed"

let version_is_what_it_was_built_from () =
  with_repo @@ fun dir ->
  Alcotest.(check string) "version" (described ()) (ok dir [ "version" ])

(* The commands in a skill's code blocks, each as its words after [git nit],
   which its help is asked for with, so that a name it doesn't have fails. *)
let skill_commands skill =
  List.filter_map
    (fun line ->
      match String.split_on_char ' ' (String.trim line) with
      | "git" :: "nit" :: words -> Some words
      | _ -> None)
    (String.split_on_char '\n' skill)

let skill_is_a_skill_file () =
  with_repo @@ fun dir ->
  match String.split_on_char '\n' (ok dir [ "skill" ]) with
  | "---" :: name :: _ -> Alcotest.check string "name" "name: git-nit" name
  | _ -> Alcotest.fail "expected front matter"

let the_skills_commands_exist () =
  with_repo @@ fun dir ->
  let check words =
    let help = ok dir (words @ [ "--help=plain" ]) in
    List.iter
      (fun option ->
        if not (Str_contains.contains help option) then
          Alcotest.failf "git nit %s has no %s" (String.concat " " words) option)
      (List.filter (String.starts_with ~prefix:"--") words)
  in
  match skill_commands (ok dir [ "skill" ]) with
  | [] -> Alcotest.fail "expected commands"
  | commands -> List.iter check commands

let body_of dir ?stdin args =
  (Api_j.review_of_string
     (ok ~as_:"agent" ?stdin dir ([ "review"; "request"; "Change a" ] @ args)))
    .body

let multi_line = {|Two
lines
|}

let a_body_from_stdin () =
  with_repo @@ fun dir ->
  Alcotest.(check string)
    "body" multi_line
    (body_of dir ~stdin:multi_line [ "-F"; "-" ])

let a_body_from_a_file () =
  with_repo @@ fun dir ->
  let path = Filename.concat dir "body.md" in
  Out_channel.with_open_text path (fun oc -> output_string oc multi_line);
  Alcotest.(check string) "body" multi_line (body_of dir [ "--file"; path ])

let a_dash_message_is_text () =
  with_repo @@ fun dir ->
  Alcotest.(check string)
    "body" "-"
    (body_of dir ~stdin:multi_line [ "-m"; "-" ])

let message_and_file_fail () =
  with_repo @@ fun dir ->
  let r =
    cli ~as_:"agent" dir
      [ "review"; "request"; "Change a"; "-m"; "x"; "-F"; "-" ]
  in
  Alcotest.check int "usage error" 124 r.code;
  Alcotest.(check bool) "says why" true (Str_contains.contains r.out "not both")

let a_missing_required_body_fails () =
  with_repo @@ fun dir ->
  ignore (request ~as_:"agent" dir);
  let r = cli ~as_:"agent" dir [ "thread"; "reply"; "1"; "1" ] in
  Alcotest.check int "usage error" 124 r.code;
  Alcotest.(check bool)
    "says why" true
    (Str_contains.contains r.out "the text is required")

let tests =
  [
    case "a closed pipe ends it quietly" a_closed_pipe_ends_it_quietly;
    case "a path can be written another way" a_path_can_be_written_another_way;
    case "the review loop" the_review_loop;
    case "show says who closed" show_says_who_closed;
    case "closing says how" closing_says_how;
    case "editing a review" editing_a_review;
    case "a range of lines" a_range_of_lines;
    case "editing a draft entry" editing_a_draft_entry;
    case "lines that are not numbers from 1 fail"
      lines_that_are_not_numbers_from_1_fail;
    case "watch takes a filter" watch_takes_a_filter;
    case "one thread is shown" one_thread_is_shown;
    case "an error is JSON with its facts" an_error_is_json_with_its_facts;
    case "an unknown review names it" an_unknown_review_names_it;
    case "the name comes from git config" the_name_comes_from_git_config;
    case "no name fails" no_name_fails;
    case "--agent needs a name"
      (an_agent_needs_a_name [ "review"; "request"; "Change a"; "--agent" ]);
    case "GIT_NIT_AGENT needs a name"
      (an_agent_needs_a_name
         ~env:[ ("GIT_NIT_AGENT", "1") ]
         [ "review"; "request"; "Change a" ]);
    case "a read as an agent needs a name"
      (an_agent_needs_a_name [ "review"; "list"; "--agent" ]);
    case "an agent named by the environment" an_agent_named_by_the_environment;
    case "--agent says so" agent_says_so;
    case "the environment says agent" the_environment_says_agent;
    case "a person by default" a_person_by_default;
    case "a name keeps its kind" a_name_keeps_its_kind;
    case "reviews are listed in order" reviews_are_listed_in_order;
    case "a bad GIT_NIT_AGENT fails" a_bad_agent_variable_fails;
    case "a bad --index-poll fails" a_bad_index_poll_fails;
    case "serve refuses bad keys" serve_refuses_bad_keys;
    case "serve refuses an unknown theme" serve_refuses_an_unknown_theme;
    case "serve refuses an invalid colour" serve_refuses_an_invalid_colour;
    case "the man pages are the help" man_pages_are_the_help;
    case "serve warns until the index command is answered"
      serve_warns_until_the_index_command_is_answered;
    case "index show says where the command is set"
      index_show_says_where_the_command_is_set;
    case "serve opens the browser" serve_opens_the_browser;
    case "serve --no-open leaves the browser" no_open_leaves_the_browser;
    case "a browser that fails is a warning" a_browser_that_fails_is_a_warning;
    case "serve stores the port it picks" serve_stores_the_port_it_picks;
    case "serve reuses the stored port" serve_reuses_the_stored_port;
    case "--port wins over the stored port" the_port_flag_wins;
    case "a stored port in use fails" a_stored_port_in_use_fails;
    case "a second serve shows the first" a_second_serve_shows_the_first;
    case "a serve from another worktree shows the first"
      a_serve_from_another_worktree_shows_the_first;
    case "a second serve opens the browser" a_second_serve_opens_the_browser;
    case "another repository's serve is in use"
      another_repositorys_serve_is_in_use;
    case "a port held by something that isn't HTTP fails"
      (a_port_held_by_something_else_fails {|SSH-2.0-OpenSSH_9.6
|});
    case "a port held by another HTTP server fails"
      (a_port_held_by_something_else_fails
         "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n");
    case "a stored port that is not a port fails"
      a_stored_port_that_is_not_a_port_fails;
    case "a --port that is not a port fails"
      a_port_flag_that_is_not_a_port_fails;
    case "-F - reads the body from stdin" a_body_from_stdin;
    case "-F reads the body from a file" a_body_from_a_file;
    case "-m - is the text -" a_dash_message_is_text;
    case "-m and -F together fail" message_and_file_fail;
    case "a required body missing fails" a_missing_required_body_fails;
    case "version is what it was built from" version_is_what_it_was_built_from;
    case "skill is a skill file" skill_is_a_skill_file;
    case "the skill's commands exist" the_skills_commands_exist;
  ]
