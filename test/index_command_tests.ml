open Model
open Review
open Types
open Fixtures

let commit_command dir text = write dir Index_command.file text

let make_scip = {|[index]
	command = make scip
|}

let command ?global dir =
  Option.map Index_command.to_string
    (with_config ?global dir Core.index_command)

let check_command = Alcotest.(check (option string)) "command"

let no_file_is_no_command () =
  with_repo (fun dir -> check_command None (command dir))

let a_file_without_the_setting_is_no_command () =
  with_repo (fun dir ->
      commit_command dir {|[other]
	command = make scip
|};
      check_command None (command dir))

let the_file_sets_the_command () =
  with_repo (fun dir ->
      commit_command dir
        {|# how to index this project
[index]
	command = "nix develop -c make scip; echo '#done'"
|};
      check_command (Some "nix develop -c make scip; echo '#done'")
        (command dir))

let git_config_does_not_set_the_command () =
  with_repo (fun dir ->
      local dir make_scip;
      check_command None (command dir ~global:make_scip))

let expect_error text check =
  with_repo (fun dir ->
      commit_command dir text;
      match command dir with
      | _ -> Alcotest.fail "expected an error"
      | exception Error.Error e -> check e)

let not_one_line text value () =
  expect_error text (function
    | Invalid_index_command v as e ->
        Alcotest.(check string) "value" value v;
        Alcotest.(check string)
          "message"
          (Format.asprintf
             ".git-nit.config sets index.command to %S, which isn't one line \
              of text"
             value)
          (Error.message e)
    | e -> Alcotest.failf "got %s" (Error.kind e))

let a_malformed_file_fails () =
  expect_error "[index" (function
    | Git_failed _ -> ()
    | e -> Alcotest.failf "got %s" (Error.kind e))

let parsed s =
  match Index_command.of_string s with
  | Some c -> c
  | None -> Alcotest.failf "%S isn't a command" s

let answer : Index_answer.t option Alcotest.testable =
  Alcotest.testable
    (fun ppf (a : Index_answer.t option) ->
      Format.pp_print_string ppf
        (match a with
        | Some Approve -> "approved"
        | Some Refuse -> "refused"
        | None -> "not asked"))
    ( = )

let check_answer ?global dir what expected command =
  Alcotest.check answer what expected
    (with_config ?global dir (fun env -> Core.index_answer env (parsed command)))

let give dir command answer =
  with_config dir (fun env ->
      Core.answer_index_command env (parsed command) answer)

let an_answer_is_for_its_command_only () =
  with_repo (fun dir ->
      check_answer dir "before" None "make scip";
      give dir "make scip" Approve;
      give dir "just scip" Approve;
      give dir "rm -rf /" Refuse;
      check_answer dir "first" (Some Approve) "make scip";
      check_answer dir "second" (Some Approve) "just scip";
      check_answer dir "refused" (Some Refuse) "rm -rf /";
      check_answer dir "changed" None "make scip2")

let another_worktree_has_the_answer () =
  with_repo (fun dir ->
      give dir "make scip" Approve;
      sh dir "git worktree add -q .git/other main";
      check_answer
        (Filename.concat dir ".git/other")
        "in the worktree" (Some Approve) "make scip")

let answering_again_replaces_the_answer () =
  with_repo (fun dir ->
      give dir "make scip" Approve;
      give dir "make scip" Refuse;
      check_answer dir "refused" (Some Refuse) "make scip";
      sh dir
        "test \"$(git config --local --get-all 'nit.index-command.make \
         scip.approved')\" = n")

let a_command_with_punctuation_keeps_its_answer () =
  with_repo (fun dir ->
      let command = {|make scip ARGS="a.b"; echo '#done' \ ]|} in
      give dir command Approve;
      check_answer dir "same" (Some Approve) command;
      check_answer dir "another case" None (String.uppercase_ascii command))

let global_config_can_answer () =
  with_repo (fun dir ->
      check_answer dir "globally" (Some Approve) "make scip"
        ~global:{|[nit "index-command.make scip"]
	approved = y
|})

let another_answer_fails () =
  with_repo (fun dir ->
      local dir {|[nit "index-command.make scip"]
	approved = maybe
|};
      match
        with_config dir (fun env -> Core.index_answer env (parsed "make scip"))
      with
      | _ -> Alcotest.fail "expected an error"
      | exception Error.Error (Invalid_index_answer (_, "maybe") as e) ->
          Alcotest.(check string)
            "message"
            "git config's nit.index-command.make scip.approved is \"maybe\", \
             which is neither y nor n"
            (Error.message e))

(* What [Index_prompt.ask] answers when [typed] is typed, and what it prints. *)
let ask typed =
  let file = Filename.temp_file "git-nit-prompt" ".in" in
  Fun.protect
    ~finally:(fun () -> Sys.remove file)
    (fun () ->
      Out_channel.with_open_text file (fun oc -> output_string oc typed);
      let printed = Buffer.create 256 in
      let ppf = Format.formatter_of_buffer printed in
      let given =
        In_channel.with_open_text file (fun input ->
            Index_prompt.ask input ppf (parsed "make scip"))
      in
      (given, Buffer.contents printed))

let the_prompt_reads_an_answer () =
  List.iter
    (fun (typed, expected) ->
      let given, printed = ask typed in
      Alcotest.check answer (String.escaped typed) expected given;
      Alcotest.(check bool)
        "shows the command" true
        (Str_contains.contains printed "    make scip\n"))
    [
      ("y\n", Some Index_answer.Approve);
      ("Yes\n", Some Approve);
      ("n\n", Some Refuse);
      ("NO\n", Some Refuse);
      ("\nmaybe\ny\n", Some Approve);
      ("", None);
      ("maybe\n", None);
    ]

let tests =
  let case name f = Alcotest.test_case name `Quick f in
  [
    case "no file is no command" no_file_is_no_command;
    case "a file without the setting is no command"
      a_file_without_the_setting_is_no_command;
    case "the file sets the command" the_file_sets_the_command;
    case "git config doesn't set the command"
      git_config_does_not_set_the_command;
    case "a command of two lines fails"
      (not_one_line {|[index]
	command = "make scip\nrm -rf ."
|}
         {|make scip
rm -rf .|});
    case "an empty command fails" (not_one_line {|[index]
	command =
|} "");
    case "a command without a value fails"
      (not_one_line {|[index]
	command
|} "");
    case "a malformed file fails" a_malformed_file_fails;
    case "an answer is for its command only" an_answer_is_for_its_command_only;
    case "another worktree has the answer" another_worktree_has_the_answer;
    case "answering again replaces the answer"
      answering_again_replaces_the_answer;
    case "a command with punctuation keeps its answer"
      a_command_with_punctuation_keeps_its_answer;
    case "another answer fails" another_answer_fails;
    case "global config can answer" global_config_can_answer;
    case "the prompt reads an answer" the_prompt_reads_an_answer;
  ]
