open Model
open Types
open Fixtures

let in_repo dir f =
  Eio_main.run @@ fun stdenv ->
  Eio.Switch.run @@ fun sw ->
  Git.discover ~sw (Eio.Stdenv.process_mgr stdenv) (Path.of_string dir) |> f

let oid dir rev = Oid.of_string (git_out dir [ "rev-parse"; rev ])
let text = Alcotest.(option string)
let lines = Alcotest.(option (array string))

let blob_at repo commit path =
  Git.file repo commit (Path.of_string path)
  |> Option.map @@ fun (file : file_version) -> Blob_id.to_string file.blob

let files_as_git_lists_them () =
  with_repo @@ fun dir ->
  sh dir
    "mkdir -p x/y && echo deep > x/y/z.txt && echo spaced > 'x/a b' && echo é \
     > x/é && echo run > run && chmod +x run && ln -s a.txt link && git add -A \
     && git update-index --add --cacheinfo 160000,$(git rev-parse HEAD),module \
     && git commit -q -m files";
  in_repo dir @@ fun repo ->
  let head = Git.head repo in
  let mode path =
    Git.file repo head (Path.of_string path)
    |> Option.map (fun (file : file_version) ->
        match file.mode with
        | `Regular -> "regular"
        | `Executable -> "executable"
        | `Symlink -> "symlink"
        | `Submodule -> "submodule")
  in
  let has path =
    Alcotest.check text path
      (Some (git_out dir [ "rev-parse"; "HEAD:" ^ path ]))
      (blob_at repo head path)
  in
  List.iter has [ "a.txt"; "x/y/z.txt"; "x/a b"; "x/é"; "run"; "link" ];
  Alcotest.check text "regular" (Some "regular") (mode "a.txt");
  Alcotest.check text "executable" (Some "executable") (mode "run");
  Alcotest.check text "symlink" (Some "symlink") (mode "link");
  Alcotest.check text "submodule" (Some "submodule") (mode "module");
  List.iter
    (fun path -> Alcotest.check text path None (blob_at repo head path))
    [
      "x";
      "x/y";
      "none";
      "x/none";
      "a.txt/b";
      "module/a";
      "../a.txt";
      ".";
      "a\nb";
    ]

let contents_are_whole () =
  with_repo @@ fun dir ->
  let big = String.init 300_000 (fun i -> Char.chr (i * 7 mod 256)) in
  write dir "big" big;
  write dir "empty" "";
  sh dir "git add -A && git commit -q -m contents";
  in_repo dir @@ fun repo ->
  let head = Git.head repo in
  let contents path =
    Option.bind (blob_at repo head path) @@ fun id ->
    Git.blob repo (Blob_id.of_string id)
  in
  Alcotest.(check bool) "big" true (contents "big" = Some big);
  Alcotest.check text "empty" (Some "") (contents "empty");
  Alcotest.check lines "lines"
    (Some [| "one"; "two changed"; "three"; "four" |])
    (Git.file_lines repo head (Path.of_string "a.txt"))

let later_commits_are_found () =
  with_repo @@ fun dir ->
  in_repo dir @@ fun repo ->
  let exists rev = Git.commit_exists repo (oid dir rev) in
  Alcotest.(check bool) "before" true (exists "HEAD");
  sh dir "git commit -q --allow-empty -m later";
  Alcotest.(check bool) "after" true (exists "HEAD");
  sh dir "git gc -q --prune=now";
  Alcotest.(check bool) "once packed" true (exists "HEAD");
  Alcotest.(check bool) "a tree" false (exists "HEAD^{tree}")

let kill_reader () =
  let command =
    Format.asprintf "pkill -KILL -P %d -f 'cat-file --batch-comman[d]'"
      (Unix.getpid ())
  in
  Alcotest.(check int) "killed" 0 (Sys.command command)

let a_dead_process_is_started_again () =
  with_repo @@ fun dir ->
  in_repo dir @@ fun repo ->
  let head = Git.head repo in
  let exists () = Git.commit_exists repo head in
  Alcotest.(check bool) "before" true (exists ());
  kill_reader ();
  Alcotest.(check bool) "after" true (exists ())

let a_repository_that_is_gone_fails () =
  with_repo @@ fun dir ->
  in_repo dir @@ fun repo ->
  let head = Git.head repo in
  sh dir "mv .git gone";
  Fun.protect ~finally:(fun () -> sh dir "mv gone .git") @@ fun () ->
  match Git.commit_exists repo head with
  | _ -> Alcotest.fail "expected git_failed"
  | exception Error.Error (Git_failed (_, stderr)) ->
      Alcotest.(check bool)
        "says why" true
        (Str_contains.contains stderr "cannot change to")

let a_removed_worktree_still_reads_the_repository () =
  with_repo @@ fun dir ->
  sh dir "git worktree add -q -b other .git/other main";
  in_repo (Filename.concat dir ".git/other") @@ fun repo ->
  sh dir "git worktree remove .git/other";
  let feature = oid dir "feature" in
  Alcotest.(check (option string))
    "a branch"
    (Some (Oid.to_string feature))
    (Git.resolve_branch repo "feature" |> Option.map Oid.to_string);
  let base = Git.merge_base repo ~base:"main" feature in
  let diff = Git.diff repo ~from:base ~to_:feature in
  Alcotest.(check int) "a diff" 1 (List.length diff.files);
  match Git.head repo with
  | _ -> Alcotest.fail "expected git_failed"
  | exception Error.Error (Git_failed (_, stderr)) ->
      Alcotest.(check bool)
        "its own HEAD is gone" true
        (Str_contains.contains stderr "cannot change to")

let fibers_get_their_own_answers () =
  with_repo @@ fun dir ->
  in_repo dir @@ fun repo ->
  let head = Git.head repo in
  let first path =
    Git.file_lines repo head (Path.of_string path)
    |> Option.map (fun lines -> lines.(0))
  in
  List.init 40 (fun i ->
      if i mod 2 = 0 then ("a.txt", "one") else ("b.txt", "bee"))
  |> Eio.Fiber.List.iter @@ fun (path, expected) ->
     Alcotest.check text path (Some expected) (first path)

let a_cancelled_read_leaves_no_answer_behind () =
  with_repo @@ fun dir ->
  write dir "big" (String.make 3_000_000 'x');
  sh dir "git add -A && git commit -q -m big";
  in_repo dir @@ fun repo ->
  let head = Git.head repo in
  let big = Git.file_lines repo head in
  Eio.Fiber.first
    (fun () -> ignore (big (Path.of_string "big") : string array option))
    (fun () -> Eio.Fiber.yield ());
  Alcotest.check lines "the next answer" (Some [| "bee" |])
    (Git.file_lines repo head (Path.of_string "b.txt"))

let languages_are_the_commits_own () =
  with_repo @@ fun dir ->
  let commit_attributes text =
    write dir ".gitattributes" text;
    sh dir "git add -A && git commit -q -m attributes"
  in
  commit_attributes "a.txt linguist-language=OCaml";
  commit_attributes "a.txt linguist-language=Rust";
  in_repo dir @@ fun repo ->
  let language rev path =
    Option.bind (Git.file repo (oid dir rev) (Path.of_string path))
    @@ fun (file : file_version) -> file.language
  in
  let check rev path expected =
    Alcotest.check text (rev ^ " " ^ path) expected (language rev path)
  in
  check "HEAD" "a.txt" (Some "Rust");
  check "HEAD" "b.txt" None;
  check "HEAD~1" "a.txt" (Some "OCaml");
  check "HEAD" "a.txt" (Some "Rust");
  List.init 40 (fun i ->
      if i mod 2 = 0 then ("HEAD", "Rust") else ("HEAD~1", "OCaml"))
  |> Eio.Fiber.List.iter @@ fun (rev, expected) ->
     check rev "a.txt" (Some expected)

let tests =
  [
    case "languages are the commit's own" languages_are_the_commits_own;
    case "files, as git lists them" files_as_git_lists_them;
    case "contents are whole" contents_are_whole;
    case "later commits are found" later_commits_are_found;
    case "a dead process is started again" a_dead_process_is_started_again;
    case "a repository that is gone fails" a_repository_that_is_gone_fails;
    case "a removed worktree still reads the repository"
      a_removed_worktree_still_reads_the_repository;
    case "fibers get their own answers" fibers_get_their_own_answers;
    case "a cancelled read leaves no answer behind"
      a_cancelled_read_leaves_no_answer_behind;
  ]
