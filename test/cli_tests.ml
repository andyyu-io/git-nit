open Git_nit
open Types
open Fixtures

let exe = Filename.concat (Sys.getcwd ()) "../bin/main.exe"

type result = { code : int; out : string }

(* Run the CLI in [dir], as [as_] if given, else with no name in the
   environment, and with [env]'s variables. *)
let cli ?as_ ?(env = []) dir args =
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
       GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 %s %s %s > %s 2>&1"
      (Filename.quote dir) assignments (Filename.quote exe)
      (String.concat " " (List.map Filename.quote args))
      (Filename.quote file)
  in
  let code = Sys.command command in
  let out = In_channel.with_open_text file In_channel.input_all in
  Sys.remove file;
  { code; out }

let ok ?as_ ?env dir args =
  let r = cli ?as_ ?env dir args in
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

let string = Alcotest.string
let int = Alcotest.int

let request ?as_ dir =
  let review = Api_j.review_of_string (ok ?as_ dir [ "request"; "Change a" ]) in
  Review_id.to_string review.id

let the_review_loop () =
  with_repo (fun dir ->
      let rid = request ~as_:"agent" dir in
      let entry =
        Api_j.draft_entry_of_string
          (ok ~as_:"you" dir [ "comment"; rid; "a.txt"; "2"; "-m"; "why?" ])
      in
      Alcotest.check int "drafted on revision 1" 1
        (Revision_no.to_int entry.revision);
      let submitted =
        Api_j.submitted_of_string (ok ~as_:"you" dir [ "submit"; rid ])
      in
      Alcotest.check int "no conflicts" 0 (List.length submitted.conflicts);
      (match
         String.split_on_char '\n'
           (String.trim (ok ~as_:"agent" dir [ "watch"; rid; "--once" ]))
       with
      | [ line ] -> (
          match Api_j.event_of_string line with
          | `Batch b ->
              Alcotest.check int "one thread" 1 (List.length b.threads)
          | `Revision _ | `Closed _ -> Alcotest.fail "expected a batch")
      | lines -> Alcotest.failf "expected one event, got %d" (List.length lines));
      ignore (ok ~as_:"agent" dir [ "addressed"; rid; "1"; "-m"; "done" ]);
      ignore (ok ~as_:"agent" dir [ "submit"; rid ]);
      let addressed =
        Yojson.Safe.Util.to_list
          (Yojson.Safe.from_string
             (ok ~as_:"you" dir [ "threads"; rid; "--state"; "addressed" ]))
      in
      Alcotest.check int "one addressed thread" 1 (List.length addressed);
      let detail =
        Api_j.review_detail_of_string (ok ~as_:"you" dir [ "show"; rid ])
      in
      Alcotest.check int "two batches" 2 (List.length detail.batches))

let a_range_of_lines () =
  with_repo (fun dir ->
      let rid = request ~as_:"agent" dir in
      let entry =
        Api_j.draft_entry_of_string
          (ok ~as_:"you" dir [ "comment"; rid; "a.txt"; "1-2"; "-m"; "why?" ])
      in
      match entry.action with
      | `Start_thread s ->
          Alcotest.check string "quoted" {|one
two changed|} s.quoted
      | `Reply _ | `Set_state _ -> Alcotest.fail "expected a new thread")

let lines_that_are_not_numbers_fail () =
  with_repo (fun dir ->
      let rid = request ~as_:"agent" dir in
      let r =
        cli ~as_:"you" dir [ "comment"; rid; "a.txt"; "two"; "-m"; "x" ]
      in
      Alcotest.check int "usage error" 124 r.code)

let an_error_is_json_with_its_facts () =
  with_repo (fun dir ->
      let rid = request ~as_:"agent" dir in
      ignore (ok ~as_:"you" dir [ "comment"; rid; "a.txt"; "2"; "-m"; "why?" ]);
      ignore (ok ~as_:"you" dir [ "submit"; rid ]);
      let f = failure ~as_:"agent" dir [ "resolve"; rid; "1" ] in
      Alcotest.check string "error" {|"reviewer_only"|} (field "error" f);
      Alcotest.check string "action" {|"resolve_thread"|} (field "action" f);
      Alcotest.check string "message" {|"only a reviewer may resolve a thread"|}
        (field "message" f))

let an_unknown_review_names_it () =
  with_repo (fun dir ->
      let f = failure ~as_:"you" dir [ "show"; "99" ] in
      Alcotest.check string "error" {|"review_not_found"|} (field "error" f);
      Alcotest.check string "review" "99" (field "review" f))

let the_name_comes_from_git_config () =
  with_repo (fun dir ->
      sh dir "git config user.name Dana";
      let review = Api_j.review_of_string (ok dir [ "request"; "Change a" ]) in
      Alcotest.check string "author" "Dana"
        (Author.to_string review.author.name))

let no_name_fails () =
  with_repo (fun dir ->
      let f = failure dir [ "list" ] in
      Alcotest.check string "error" {|"no_author"|} (field "error" f))

let an_agent_needs_a_name ?env args () =
  with_repo (fun dir ->
      sh dir "git config user.name Dana";
      let f = failure ?env dir args in
      Alcotest.check string "error" {|"agent_needs_name"|} (field "error" f))

let an_agent_named_by_the_environment () =
  with_repo (fun dir ->
      sh dir "git config user.name Dana";
      let review =
        Api_j.review_of_string
          (ok
             ~env:[ ("GIT_NIT_AUTHOR", "claude"); ("GIT_NIT_AGENT", "1") ]
             dir [ "request"; "Change a" ])
      in
      Alcotest.check string "author" "claude"
        (Author.to_string review.author.name);
      Alcotest.check string "kind" "agent"
        (Author_kind.to_string review.author.kind))

let kind_of_requester ?env args dir =
  let review = Api_j.review_of_string (ok ~as_:"claude" ?env dir args) in
  Author_kind.to_string review.author.kind

let agent_says_so () =
  with_repo (fun dir ->
      Alcotest.check string "--agent" "agent"
        (kind_of_requester [ "request"; "Change a"; "--agent" ] dir))

let the_environment_says_agent () =
  with_repo (fun dir ->
      Alcotest.check string "GIT_NIT_AGENT=1" "agent"
        (kind_of_requester
           ~env:[ ("GIT_NIT_AGENT", "1") ]
           [ "request"; "Change a" ] dir))

let a_person_by_default () =
  with_repo (fun dir ->
      Alcotest.check string "no flag" "person"
        (kind_of_requester [ "request"; "Change a" ] dir))

let a_name_keeps_its_kind () =
  with_repo (fun dir ->
      let rid = request ~as_:"claude" dir in
      let f =
        failure ~as_:"claude" dir
          [ "comment"; rid; "a.txt"; "2"; "-m"; "x"; "--agent" ]
      in
      Alcotest.check string "error" {|"author_kind_mismatch"|} (field "error" f);
      Alcotest.check string "acted as" {|"person"|} (field "acted_as" f);
      Alcotest.check string "claimed" {|"agent"|} (field "claimed" f))

let a_bad_agent_variable_fails () =
  with_repo (fun dir ->
      let r =
        cli ~as_:"claude" ~env:[ ("GIT_NIT_AGENT", "maybe") ] dir [ "list" ]
      in
      Alcotest.check int "usage error" 124 r.code)

let serve_refuses_bad_keys () =
  with_repo (fun dir ->
      Fixtures.sh dir "git config nit.keys.help hyper+h";
      let f = failure ~as_:"you" dir [ "serve" ] in
      Alcotest.check string "error" {|"invalid_key"|} (field "error" f);
      Alcotest.check string "action" {|"help"|} (field "action" f);
      Alcotest.check string "problem" {|"unknown_modifier"|} (field "problem" f))

let man_page name =
  In_channel.with_open_text
    (Filename.concat (Sys.getcwd ()) (Format.asprintf "../bin/man1/%s.1" name))
    In_channel.input_all

let man_pages_are_the_help () =
  let here = Sys.getcwd () in
  Alcotest.check string "git-nit"
    (ok here [ "--help=groff" ])
    (man_page "git-nit");
  Alcotest.check string "git-nit-request"
    (ok here [ "request"; "--help=groff" ])
    (man_page "git-nit-request")

let tests =
  let case name f = Alcotest.test_case name `Quick f in
  [
    case "the review loop" the_review_loop;
    case "a range of lines" a_range_of_lines;
    case "lines that are not numbers fail" lines_that_are_not_numbers_fail;
    case "an error is JSON with its facts" an_error_is_json_with_its_facts;
    case "an unknown review names it" an_unknown_review_names_it;
    case "the name comes from git config" the_name_comes_from_git_config;
    case "no name fails" no_name_fails;
    case "--agent needs a name"
      (an_agent_needs_a_name [ "request"; "Change a"; "--agent" ]);
    case "GIT_NIT_AGENT needs a name"
      (an_agent_needs_a_name
         ~env:[ ("GIT_NIT_AGENT", "1") ]
         [ "request"; "Change a" ]);
    case "a read as an agent needs a name"
      (an_agent_needs_a_name [ "list"; "--agent" ]);
    case "an agent named by the environment" an_agent_named_by_the_environment;
    case "--agent says so" agent_says_so;
    case "the environment says agent" the_environment_says_agent;
    case "a person by default" a_person_by_default;
    case "a name keeps its kind" a_name_keeps_its_kind;
    case "a bad GIT_NIT_AGENT fails" a_bad_agent_variable_fails;
    case "serve refuses bad keys" serve_refuses_bad_keys;
    case "the man pages are the help" man_pages_are_the_help;
  ]
