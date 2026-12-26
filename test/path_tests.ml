open Fixtures

let text = Path.to_string
let path = Path.of_string

let check_path name expected found =
  Alcotest.(check string) name expected (text found)

let check_option name expected found =
  Alcotest.(check (option string)) name expected found

let two_ways_of_writing_a_path_are_equal () =
  List.iter
    (fun (written, expected) -> check_path written expected (path written))
    [
      ("a/b", "a/b");
      ("./a//b/", "a/b");
      ("a/./b", "a/b");
      ("", ".");
      (".", ".");
      ("./", ".");
      ("/", "/");
      ("//a/", "/a");
      ("a/../b", "a/../b");
      (".git-nit", ".git-nit");
    ]

let a_path_joins_another () =
  check_path "relative" "a/b/c" (Path.join (path "a/b") (path "c"));
  check_path "from here" "a" (Path.join Path.here (path "a"));
  check_path "here itself" "a" (Path.join (path "a") Path.here);
  check_path "from the root" "/a" Path.(path "/" / "a");
  check_path "an absolute one replaces it" "/b" Path.(path "/a" / "/b")

let a_path_has_a_parent () =
  let parent text' = Option.map text (Path.parent (path text')) in
  check_option "a file" (Some "a/b") (parent "a/b/c");
  check_option "one component" (Some ".") (parent "a");
  check_option "one below the root" (Some "/") (parent "/a");
  check_option "here" None (parent ".");
  check_option "the root" None (parent "/")

let a_path_has_a_name_and_an_extension () =
  let name text = Path.file_name (path text) in
  let prefix text = Path.file_prefix (path text) in
  let extension text = Path.extension (path text) in
  check_option "a name" (Some "b.ml") (name "a/b.ml");
  check_option "here has none" None (name ".");
  check_option "nor has the root" None (name "/");
  check_option "nor has a path up" None (name "a/..");
  check_option "up to the first dot" (Some "a") (prefix "b.d/a.test.ml");
  check_option "all of it without a dot" (Some "Makefile") (prefix "Makefile");
  check_option "not a dot that starts it" (Some ".a") (prefix ".a.yml");
  check_option "nor two" (Some "..a") (prefix "..a");
  check_option "here has no prefix" None (prefix ".");
  check_option "the last extension" (Some "ml") (extension "a.test.ml");
  check_option "a directory's isn't the file's" None (extension "a.d/b");
  check_option "a first dot starts the name" None (extension ".bashrc");
  check_option "a last dot" (Some "") (extension "a.")

let a_prefix_is_whole_components () =
  let strip prefix text' =
    Option.map text (Path.strip_prefix ~prefix:(path prefix) (path text'))
  in
  check_option "below it" (Some "b/c") (strip "/a" "/a/b/c");
  check_option "itself" (Some ".") (strip "a" "a");
  check_option "from here" (Some "a/b") (strip "." "a/b");
  check_option "from the root" (Some "a") (strip "/" "/a");
  check_option "a name that starts the same" None (strip "/a" "/ab/c");
  check_option "above it" None (strip "a/b" "a");
  check_option "an absolute path isn't from here" None (strip "." "/a");
  check_option "nor a relative one from the root" None (strip "/" "a")

let paths_sort_as_git_sorts_them () =
  Alcotest.(check (list string))
    "by bytes"
    [ "a-b"; "a.ml"; "a/x.ml"; "b" ]
    (List.map text
       (List.sort Path.compare (List.map path [ "b"; "a/x.ml"; "a.ml"; "a-b" ])))

let with_dir f =
  Eio_main.run @@ fun stdenv ->
  let fs = Eio.Stdenv.fs stdenv in
  Fs.with_temp_dir fs ~prefix:"git-nit-fs" (f fs)

let a_file_is_written_and_read () =
  with_dir @@ fun fs dir ->
  let path = Path.(dir / "a.txt") in
  Alcotest.(check bool) "not there yet" false (Fs.exists fs path);
  Fs.write fs path "a longer text";
  Fs.write fs path "short";
  Alcotest.(check string) "replaced" "short" (Fs.read fs path);
  Alcotest.(check bool) "there" true (Fs.exists fs path);
  Alcotest.(check bool) "a file" true (Fs.is_file fs path);
  Alcotest.(check bool) "a directory isn't" false (Fs.is_file fs dir);
  Alcotest.(check (list string))
    "listed" [ "a.txt" ]
    (List.map text (Fs.read_dir fs dir))

let nothing_is_below_a_file () =
  with_dir @@ fun fs dir ->
  Fs.write fs Path.(dir / "a") "";
  Alcotest.(check bool) "nothing" false (Fs.exists fs Path.(dir / "a/b"))

let a_temp_dir_is_removed () =
  Eio_main.run @@ fun stdenv ->
  let fs = Eio.Stdenv.fs stdenv in
  let dir =
    Fs.with_temp_dir fs ~prefix:"git-nit-fs" @@ fun dir ->
    Fs.write fs Path.(dir / "a") "";
    dir
  in
  Alcotest.(check bool) "gone" false (Fs.exists fs dir)

let canonicalizing_follows_symlinks () =
  with_dir @@ fun fs dir ->
  Fs.write fs Path.(dir / "a") "";
  Eio.Path.symlink ~link_to:"a" (Fs.eio fs Path.(dir / "link"));
  let canonical name =
    Option.bind (Fs.canonicalize Path.(dir / name)) Path.file_name
  in
  check_option "a link" (Some "a") (canonical "link");
  check_option "nothing there" None (canonical "missing")

let one_holds_a_lock_at_a_time () =
  with_dir @@ fun _ dir ->
  let path = Path.(dir / "lock") in
  let take () = Fs.with_lock path (fun () -> "taken") in
  Alcotest.(check (option (option string)))
    "while it's held" (Some None) (Fs.with_lock path take);
  Unix.symlink (text dir) (text Path.(dir / "link"));
  Alcotest.(check (option (option string)))
    "by another path" (Some None)
    (Fs.with_lock path (fun () ->
         Fs.with_lock Path.(dir / "link/lock") (fun () -> "taken")));
  (match Fs.with_lock path (fun () -> failwith "no") with
  | exception Failure _ -> ()
  | Some () | None -> Alcotest.fail "expected it to raise");
  Alcotest.(check (option string)) "once it's free" (Some "taken") (take ())

let a_failure_has_a_reason () =
  with_dir @@ fun fs dir ->
  let reason f =
    match f () with
    | _ -> Alcotest.fail "expected a failure"
    | exception Eio.Io (e, _) -> Fs.reason e
  in
  Alcotest.(check string)
    "missing" "No such file or directory"
    (reason (fun () -> Fs.read fs Path.(dir / "missing")));
  Alcotest.(check string)
    "a directory" "Is a directory"
    ( reason @@ fun () ->
      Fs.write fs dir "";
      "" )

let tests =
  [
    case "two ways of writing a path are equal"
      two_ways_of_writing_a_path_are_equal;
    case "a path joins another" a_path_joins_another;
    case "a path has a parent" a_path_has_a_parent;
    case "a path has a name and an extension" a_path_has_a_name_and_an_extension;
    case "a prefix is whole components" a_prefix_is_whole_components;
    case "paths sort as git sorts them" paths_sort_as_git_sorts_them;
    case "a file is written and read" a_file_is_written_and_read;
    case "nothing is below a file" nothing_is_below_a_file;
    case "a temp dir is removed" a_temp_dir_is_removed;
    case "canonicalizing follows symlinks" canonicalizing_follows_symlinks;
    case "one holds a lock at a time" one_holds_a_lock_at_a_time;
    case "a failure has a reason" a_failure_has_a_reason;
  ]
