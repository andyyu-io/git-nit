open Model
open Review
open Types

exception Too_slow of { took : Mtime.Span.t; limit : Mtime.Span.t }

let () =
  Printexc.register_printer (function
    | Too_slow { took; limit } ->
        Some
          (Format.asprintf "the test took %a, over the limit of %a"
             Mtime.Span.pp took Mtime.Span.pp limit)
    | _ -> None)

(* Runs [f], then fails if it took longer than [limit]. *)
let within limit f =
  let elapsed = Logging.stopwatch () in
  f ();
  let took = elapsed () in
  if Mtime.Span.is_longer took ~than:limit then raise (Too_slow { took; limit })

let case name f =
  Alcotest.test_case name `Quick (fun () -> within Mtime.Span.(5 * s) f)

let line n = Option.get (Line.of_one_based n)
let col n = Option.get (Col.of_one_based n)
let lines first last : Line_range.t = { first = line first; last = line last }

(* A repository with a base branch [main] and a branch [feature] that changes
   a.txt, checked out. *)

let sh dir cmd =
  let full =
    Format.asprintf
      "cd %s && export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 \
       GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t \
       GIT_COMMITTER_EMAIL=t@t && (%s) > /dev/null 2>&1"
      (Filename.quote dir) cmd
  in
  if Sys.command full <> 0 then Alcotest.failf "setup failed: %s" cmd

(* The output of a git command in a repository. *)
let git_out dir args =
  let ic =
    Unix.open_process_args_in "git"
      (Array.of_list ("git" :: "-C" :: dir :: args))
  in
  let out = In_channel.input_all ic in
  match Unix.close_process_in ic with
  | WEXITED 0 -> String.trim out
  | _ -> Alcotest.failf "git %s failed" (String.concat " " args)

let write dir path text =
  Out_channel.with_open_text (Filename.concat dir path) @@ fun oc ->
  output_string oc text

(* The file a project sets its index command in, by name. *)
let command_path = Path.to_string Index_command.path
let git_dir dir = Path.(of_string dir / ".git")

let with_repo f =
  let dir = Filename.temp_dir "git-nit-test" "" in
  Fun.protect ~finally:(fun () ->
      ignore (Sys.command (Format.asprintf "rm -rf %s" (Filename.quote dir))))
  @@ fun () ->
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
  f dir

(* Give [main] an upstream, [origin/main], in a bare repository. *)
let push_main dir =
  sh dir
    "git init -q --bare .git/origin.git && git remote add origin \
     .git/origin.git && git push -q -u origin main"

(* [feature] is rebased onto a commit, "merged", that [origin/main] has and the
   local [main] doesn't. *)
let with_stale_main f =
  with_repo @@ fun dir ->
  push_main dir;
  sh dir
    "git checkout -q main && echo sea > c.txt && git add c.txt && git commit \
     -q -m merged && git push -q && git checkout -q feature && git rebase -q \
     main && git branch -f main main~1";
  f dir

(* A field of a JSON object, written as JSON. *)
let field name fields =
  match List.assoc_opt name fields with
  | Some v -> Yojson.Safe.to_string v
  | None -> Alcotest.failf "no field %s" name

let json_object text =
  match Yojson.Safe.from_string text with
  | `Assoc fields -> fields
  | _ -> Alcotest.failf "expected a JSON object, got %s" text

(* Run [f] with git's global config in a file of its own holding [global], so
   the tests never read the real one. *)
let with_global ?(global = "") f =
  let file = Filename.temp_file "git-nit-global" ".gitconfig" in
  write (Filename.dirname file) (Filename.basename file) global;
  let before = Sys.getenv_opt "GIT_CONFIG_GLOBAL" in
  Unix.putenv "GIT_CONFIG_GLOBAL" file;
  Fun.protect
    ~finally:(fun () ->
      Unix.putenv "GIT_CONFIG_GLOBAL" (Option.value before ~default:"/dev/null");
      Sys.remove file)
    f

(* What [read] makes of the repository's config, over a global one. *)
let with_config ?global dir read =
  with_global ?global @@ fun () ->
  Eio_main.run @@ fun stdenv ->
  Session.with_open stdenv ~dir:(Path.of_string dir)
    ~actor:(Named { name = Author.of_string "you"; kind = `Person })
    read

(* Append text to the repository's own config. *)
let local dir text =
  let path = Filename.concat dir ".git/config" in
  let before = In_channel.with_open_text path In_channel.input_all in
  Out_channel.with_open_text path @@ fun oc ->
  output_string oc before;
  output_string oc text
