open Model
open Review
open Types
open Fixtures

let make_scip = {|[index]
	command = make scip
|}

let with_command ?(text = make_scip) f =
  with_repo (fun dir ->
      write dir Index_command.file text;
      f dir)

let check_command dir expected =
  Alcotest.(check (option string))
    "command" expected
    (with_config dir Core.index_command)

let approved dir command =
  with_config dir (fun env -> Core.index_approved env command)

let check_approved dir command expected =
  Alcotest.(check (option bool)) command expected (approved dir command)

let approve dir approved =
  ignore (with_config dir (fun env -> Core.approve_index_command env ~approved))

let expect_error kind f =
  match f () with
  | _ -> Alcotest.failf "expected %s" kind
  | exception Error.Error e ->
      Alcotest.(check string) "error" kind (Error.kind e);
      Alcotest.(check bool) "message" true (String.length (Error.message e) > 0)

let the_file_sets_the_command () =
  with_command (fun dir -> check_command dir (Some "make scip"))

let only_the_file_sets_the_command () =
  with_repo (fun dir ->
      local dir make_scip;
      check_command dir None;
      expect_error "no_index_command" (fun () -> approve dir true))

let a_malformed_file_fails () =
  with_command ~text:"[index" (fun dir ->
      expect_error "git_failed" (fun () -> with_config dir Core.index_command))

let an_answer_is_for_one_command () =
  with_command ~text:{|[index]
	command = "make scip ARGS=\"a.b\"; echo '#x'"
|}
    (fun dir ->
      let command = {|make scip ARGS="a.b"; echo '#x'|} in
      check_approved dir command None;
      approve dir true;
      check_approved dir command (Some true);
      check_approved dir "make scip" None;
      approve dir false;
      check_approved dir command (Some false))

let worktrees_share_the_answer () =
  with_command (fun dir ->
      approve dir true;
      sh dir "git worktree add -q .git/other main";
      check_approved (Filename.concat dir ".git/other") "make scip" (Some true))

let another_answer_fails () =
  with_repo (fun dir ->
      local dir {|[nit "index-command.make scip"]
	approved = maybe
|};
      expect_error "invalid_index_approval" (fun () -> approved dir "make scip"))

let tests =
  let case name f = Alcotest.test_case name `Quick f in
  [
    case "the file sets the command" the_file_sets_the_command;
    case "only the file sets the command" only_the_file_sets_the_command;
    case "a malformed file fails" a_malformed_file_fails;
    case "an answer is for one command" an_answer_is_for_one_command;
    case "worktrees share the answer" worktrees_share_the_answer;
    case "another answer fails" another_answer_fails;
  ]
