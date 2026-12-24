open Model
open Review
open Fixtures

let make_scip = {|[index]
	command = make scip
|}

let with_command ?(text = make_scip) f =
  with_repo @@ fun dir ->
  write dir command_path text;
  f dir

let check_command dir expected =
  Alcotest.(check (option string))
    "command" expected
    (Option.map Indexes.command_line (with_config dir Indexes.command))

let approved dir command =
  with_config dir (fun session -> Indexes.approved session command)

let check_approved dir command expected =
  Alcotest.(check (option bool)) command expected (approved dir command)

let approve dir approved =
  ignore
    (with_config dir (fun session -> Indexes.approve_command session ~approved))

let expect_error kind f =
  match f () with
  | _ -> Alcotest.failf "expected %s" kind
  | exception Error.Error e ->
      Alcotest.(check string) "error" kind (Error.kind e);
      Alcotest.(check bool) "message" true (String.length (Error.message e) > 0)

let the_file_sets_the_command () =
  with_command (fun dir -> check_command dir (Some "make scip"))

let the_files_setting_is_not_read_from_git_config () =
  with_repo @@ fun dir ->
  local dir make_scip;
  check_command dir None;
  expect_error "no_index_command" (fun () -> approve dir true)

let in_git_config = {|[nit]
	index-command = make mine
|}

let git_config_sets_the_command_without_a_file () =
  with_repo @@ fun dir ->
  local dir in_git_config;
  check_command dir (Some "make mine");
  write dir command_path make_scip;
  check_command dir (Some "make scip");
  write dir command_path "";
  check_command dir None

let global_git_config_sets_the_command () =
  with_repo @@ fun dir ->
  Alcotest.(check (option string))
    "command" (Some "make mine")
    (Option.map Indexes.command_line
       (with_config ~global:in_git_config dir Indexes.command))

let a_command_in_git_config_needs_no_answer () =
  with_repo @@ fun dir ->
  local dir in_git_config;
  let allowed session =
    match Indexes.permission session (Indexes.require_command session) with
    | Allowed -> true
    | Denied _ | Unanswered _ -> false
  in
  Alcotest.(check bool) "allowed" true (with_config dir allowed);
  let refuses approved =
    expect_error "index_command_in_git_config" (fun () -> approve dir approved)
  in
  refuses true;
  refuses false

let a_malformed_file_fails () =
  with_command ~text:"[index" @@ fun dir ->
  expect_error "git_failed" (fun () -> with_config dir Indexes.command)

let an_answer_is_for_one_command () =
  with_command ~text:{|[index]
	command = "make scip ARGS=\"a.b\"; echo '#x'"
|}
  @@ fun dir ->
  let command = {|make scip ARGS="a.b"; echo '#x'|} in
  check_approved dir command None;
  approve dir true;
  check_approved dir command (Some true);
  check_approved dir "make scip" None;
  approve dir false;
  check_approved dir command (Some false)

let a_command_can_have_several_lines () =
  with_command ~text:{|[index]
	command = "make one\nmake two"
|} @@ fun dir ->
  let command = {|make one
make two|} in
  check_command dir (Some command);
  check_approved dir command None;
  approve dir true;
  check_approved dir command (Some true);
  check_approved dir "make one" None;
  check_approved dir {|make one\nmake two|} None

let worktrees_share_the_answer () =
  with_command @@ fun dir ->
  approve dir true;
  sh dir "git worktree add -q .git/other main";
  check_approved (Filename.concat dir ".git/other") "make scip" (Some true)

let another_answer_fails () =
  with_repo @@ fun dir ->
  local dir {|[nit "index-command.make scip"]
	approved = maybe
|};
  expect_error "invalid_index_approval" (fun () -> approved dir "make scip")

let tests =
  [
    case "the file sets the command" the_file_sets_the_command;
    case "the file's setting isn't read from git config"
      the_files_setting_is_not_read_from_git_config;
    case "git config sets the command without a file"
      git_config_sets_the_command_without_a_file;
    case "global git config sets the command" global_git_config_sets_the_command;
    case "a command in git config needs no answer"
      a_command_in_git_config_needs_no_answer;
    case "a malformed file fails" a_malformed_file_fails;
    case "an answer is for one command" an_answer_is_for_one_command;
    case "a command can have several lines" a_command_can_have_several_lines;
    case "worktrees share the answer" worktrees_share_the_answer;
    case "another answer fails" another_answer_fails;
  ]
