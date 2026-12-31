(* What failures say to people: code in a message is in backticks. *)

open Model
open Types

let says name expected error () =
  Alcotest.(check string) name expected (Error.message error)

let tests =
  let case name expected error =
    Fixtures.case name (says name expected error)
  in
  [
    case "a branch" "no branch `topic/x`" (Branch_not_found "topic/x");
    case "a path and a commit" "`src/io.ml` doesn't exist in `0123456789ab`"
      (File_not_found
         ( Path.of_string "src/io.ml",
           Oid.of_string "0123456789abcdef0123456789abcdef01234567" ));
    case "a git command" "`git merge-base main HEAD` failed: fatal: no"
      (Git_failed ([ "merge-base"; "main"; "HEAD" ], "fatal: no\n"));
    case "flags and variables"
      "no name to act as: pass `--as`, set `GIT_NIT_AUTHOR` or set `user.name` \
       in git config"
      No_author;
    case "a command that isn't allowed"
      "`.git-nit` wants to run `echo \"a b\"`; run `git nit index allow` to \
       let it"
      (Index_command_not_allowed {|echo "a b"|});
    case "no index command"
      "no index command: set `index.command` in `.git-nit` or, without that \
       file, `nit.index-command` in git config, as `git nit index setup \
       --apply` does"
      No_index_command;
    case "a command that is already set"
      "already set up: `.git-nit` runs `make scip`; to change that, edit \
       `index.command` there"
      (Index_command_file_exists (Some "make scip"));
    case "a file that git config doesn't override"
      "`.git-nit` is used rather than git config, but sets no command; set \
       `index.command` there"
      (Index_command_file_exists None);
    case "no projects"
      "found no project to suggest an index command for: git tracks none of \
       `go.mod`, `setup.py`"
      (No_projects_found [ "go.mod"; "setup.py" ]);
    case "a command in git config"
      "`make scip` is set as `nit.index-command` in git config, so it runs \
       without being allowed; unset that to stop it"
      (Index_command_in_git_config "make scip");
    case "no output from indexing"
      "no output from indexing `0123456789ab`: the command hasn't run on it \
       since `git nit serve` started, or has run on another commit since"
      (No_index_log (Oid.of_string "0123456789abcdef0123456789abcdef01234567"));
    case "a command that failed" "`make scip` exited with code 2"
      (Index_command_failed ("make scip", Exited 2));
    case "a command that wrote nothing"
      "`make scip` wrote no `.scip` files to `$SCIP_OUTDIR`"
      (No_scip_files "make scip");
    case "settings and a key"
      "`next-file` and `help` both have the key `ctrl+j`; give one of them \
       another as `nit.keys.next-file` or `nit.keys.help` in git config"
      (Key_bound_twice
         ( {
             name = `Char "j";
             ctrl = true;
             alt = false;
             shift = false;
             meta = false;
           },
           `Next_file,
           `Help ));
    case "a key with shift"
      "git config's `nit.keys.help` doesn't name a key: `shift+j`: write the \
       character shift types instead, such as `J` for `shift+j` or `?` for \
       `shift+/`"
      (Invalid_key (`Help, Shift_with_character "j"));
    case "a review and a thread are numbers" "review 1 has no thread 2"
      (Thread_not_found (Review_id.of_int 1, Thread_no.of_int 2));
  ]
