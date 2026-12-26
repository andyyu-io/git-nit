open Model
open Review
open Types
open Fixtures

let in_repo dir f =
  Eio_main.run @@ fun stdenv ->
  Session.with_open stdenv ~dir:(Path.of_string dir)
    ~actor:(Named { name = Author.of_string "you"; kind = `Person })
    f

let oid dir rev = Oid.of_string (git_out dir [ "rev-parse"; rev ])
let strings = Alcotest.(list string)

let expect_error kind f =
  match f () with
  | _ -> Alcotest.failf "expected the error %s" kind
  | exception Error.Error e ->
      Alcotest.(check string) "error kind" kind (Error.kind e)

(* main to feature, in the fixture *)
let diff_of dir =
  in_repo dir @@ fun session ->
  Repository.diff session ~from:(oid dir "main") ~to_:(oid dir "feature")

let changes (f : file_diff) =
  match f.changes with
  | `Text patch -> String.lines patch
  | `Binary -> [ "binary" ]

let status (f : file_diff) =
  match f.status with
  | `Added -> "added"
  | `Deleted -> "deleted"
  | `Modified -> "modified"
  | `Renamed -> "renamed"
  | `Copied -> "copied"
  | `Type_changed -> "type_changed"

let path_of = function
  | Some (v : file_version) -> Path.to_string v.path
  | None -> "-"

let summary (f : file_diff) =
  Format.asprintf "%s %s %s" (status f) (path_of f.old) (path_of f.new_)

let only_file (d : diff) =
  match d.files with
  | [ f ] -> f
  | fs -> Alcotest.failf "expected one file, got %d" (List.length fs)

(* Make a commit on feature after the fixture's. *)
let commit dir msg change =
  change ();
  sh dir
    (Format.asprintf "git add -A && git commit -q -m %s" (Filename.quote msg))

let a_modified_file_has_hunks () =
  with_repo @@ fun dir ->
  let f = only_file (diff_of dir) in
  Alcotest.check Alcotest.string "file" "modified a.txt a.txt" (summary f);
  Alcotest.check strings "lines"
    [ "@@ -1,3 +1,4 @@"; " one"; "-two"; "+two changed"; " three"; "+four" ]
    (changes f)

let added_deleted_and_renamed () =
  with_repo @@ fun dir ->
  commit dir "files" (fun () ->
      sh dir "git mv b.txt 'moved é.txt'";
      write dir "new file.txt" "new\n";
      sh dir "chmod +x 'new file.txt'";
      sh dir "git rm -q a.txt");
  let d = diff_of dir in
  Alcotest.check strings "files"
    [ "deleted a.txt -"; "renamed b.txt moved é.txt"; "added - new file.txt" ]
    (List.map summary d.files);
  match d.files with
  | [ deleted; renamed; added ] ->
      Alcotest.check strings "deleted"
        [ "@@ -1,3 +0,0 @@"; "-one"; "-two"; "-three" ]
        (changes deleted);
      Alcotest.check strings "added" [ "@@ -0,0 +1 @@"; "+new" ] (changes added);
      Alcotest.(check bool)
        "executable" true
        (match added.new_ with
        | Some { mode = `Executable; _ } -> true
        | Some _ | None -> false);
      Alcotest.(check (option int)) "similarity" (Some 100) renamed.similarity;
      Alcotest.check strings "no lines" [] (changes renamed)
  | _ -> Alcotest.fail "expected three files"

let a_missing_newline_is_marked () =
  with_repo @@ fun dir ->
  commit dir "no newline" (fun () -> write dir "b.txt" "bee\nsting");
  let d =
    in_repo dir @@ fun session ->
    Repository.diff session ~from:(oid dir "feature~1") ~to_:(oid dir "feature")
  in
  Alcotest.check strings "lines"
    [ "@@ -1 +1,2 @@"; " bee"; "+sting"; "\\ No newline at end of file" ]
    (changes (only_file d))

let binary_files_have_no_lines () =
  with_repo @@ fun dir ->
  commit dir "binary" (fun () -> write dir "b.bin" "\000\001\002");
  let d =
    in_repo dir @@ fun session ->
    Repository.diff session ~from:(oid dir "feature~1") ~to_:(oid dir "feature")
  in
  Alcotest.check strings "changes" [ "binary" ] (changes (only_file d))

let hunks_name_their_function () =
  with_repo @@ fun dir ->
  let body n =
    String.concat "" (List.init n (fun i -> Format.asprintf "  x%d;\n" i))
  in
  commit dir "c" (fun () ->
      write dir "m.c" (Format.asprintf "int main() {\n%s}\n" (body 10)));
  commit dir "c2" (fun () ->
      write dir "m.c" (Format.asprintf "int main() {\n%s  y;\n}\n" (body 10)));
  let d =
    in_repo dir @@ fun session ->
    Repository.diff session ~from:(oid dir "feature~1") ~to_:(oid dir "feature")
  in
  match changes (only_file d) with
  | header :: _ ->
      Alcotest.(check bool)
        "heading" true
        (String.ends_with ~suffix:"@@ int main() {" header)
  | [] -> Alcotest.fail "expected a hunk"

let identical_commits_have_no_files () =
  with_repo @@ fun dir ->
  let d =
    in_repo dir @@ fun session ->
    Repository.diff session ~from:(oid dir "feature") ~to_:(oid dir "feature")
  in
  Alcotest.(check int) "files" 0 (List.length d.files)

(* Each file's path, then what .gitattributes says of it. *)
let attributes (f : file_diff) =
  let version = if Option.is_some f.new_ then f.new_ else f.old in
  Format.asprintf "%s %s %s" (path_of version)
    (if f.generated then "generated" else "-")
    (Option.bind version (fun (v : file_version) -> v.language)
    |> Option.value ~default:"-")

let attributes_of_files () =
  with_repo @@ fun dir ->
  commit dir "attributes" (fun () ->
      write dir ".gitattributes"
        {|*.x linguist-language=C++ linguist-vendored
gen/** linguist-generated=true
gen/bare linguist-generated
gen/false linguist-generated=false
gen/unset -linguist-generated
a.txt linguist-generated
no-value linguist-language
|};
      sh dir "mkdir -p gen/deep && git rm -q a.txt";
      [
        "é b.x";
        "gen/bare";
        "gen/deep/c.x";
        "gen/false";
        "gen/unset";
        "no-value";
      ]
      |> List.iter @@ fun path -> write dir path "new\n");
  Alcotest.check strings "files"
    [
      ".gitattributes - -";
      "a.txt generated -";
      "gen/bare generated -";
      "gen/deep/c.x generated C++";
      "gen/false - -";
      "gen/unset - -";
      "no-value - -";
      "é b.x - C++";
    ]
    (List.map attributes (diff_of dir).files)

let attributes_are_the_newer_commits () =
  with_repo @@ fun dir ->
  commit dir "attributes" (fun () ->
      write dir ".gitattributes" "a.txt linguist-generated\n");
  sh dir "git checkout -q main";
  let generated ~from ~to_ =
    in_repo dir (fun session ->
        Repository.diff session ~from:(oid dir from) ~to_:(oid dir to_))
    |> fun d ->
    d.files
    |> List.filter (fun (f : file_diff) -> f.generated)
    |> List.map summary
  in
  Alcotest.check strings "on a branch that isn't checked out"
    [ "modified a.txt a.txt" ]
    (generated ~from:"main" ~to_:"feature");
  Alcotest.check strings "not the older commit's" []
    (generated ~from:"feature" ~to_:"main")

let a_renamed_file_has_the_attributes_of_each_path () =
  with_repo @@ fun dir ->
  commit dir "rename" (fun () ->
      write dir ".gitattributes"
        "b.txt linguist-generated linguist-language=Old\n\
         c.txt linguist-language=New\n";
      sh dir "git mv b.txt c.txt");
  let renamed =
    (diff_of dir).files
    |> List.find (fun (f : file_diff) -> f.status = `Renamed)
  in
  let language side =
    Option.bind side @@ fun (v : file_version) -> v.language
  in
  Alcotest.(check (option string)) "old" (Some "Old") (language renamed.old);
  Alcotest.(check (option string)) "new" (Some "New") (language renamed.new_);
  Alcotest.(check bool) "generated by its new path" false renamed.generated

let a_file_has_its_language () =
  with_repo @@ fun dir ->
  commit dir "attributes" (fun () ->
      write dir ".gitattributes" "a.txt linguist-language=C++\n");
  let language rev =
    in_repo dir @@ fun session ->
    (Repository.file session (oid dir rev) (Path.of_string "a.txt")).language
  in
  Alcotest.(check (option string)) "given" (Some "C++") (language "feature");
  Alcotest.(check (option string)) "none" None (language "main")

let commits_oldest_first () =
  with_repo @@ fun dir ->
  commit dir "second\n\nwith a body\n" (fun () -> write dir "c.txt" "c\n");
  let cs =
    in_repo dir @@ fun session ->
    Repository.commits session ~from:(oid dir "main") ~to_:(oid dir "feature")
  in
  Alcotest.check strings "subjects" [ "change"; "second" ]
    (List.map (fun (c : commit) -> c.subject) cs);
  Alcotest.check strings "bodies" [ ""; "with a body" ]
    (List.map (fun (c : commit) -> c.body) cs);
  match cs with
  | [ first; second ] ->
      Alcotest.check strings "parents"
        [ Oid.to_string first.oid ]
        (List.map Oid.to_string second.parents);
      Alcotest.(check string) "author" "t" first.author
  | _ -> Alcotest.fail "expected two commits"

let a_blob_by_id () =
  with_repo @@ fun dir ->
  let f = only_file (diff_of dir) in
  match f.new_ with
  | Some v ->
      Alcotest.(check string)
        "contents" "one\ntwo changed\nthree\nfour\n"
        (in_repo dir (fun session -> Repository.blob session v.blob))
  | None -> Alcotest.fail "expected a new side"

let unknown_objects_are_errors () =
  with_repo @@ fun dir ->
  let nowhere = String.make 40 'a' in
  let tree = git_out dir [ "rev-parse"; "main^{tree}" ] in
  in_repo dir @@ fun session ->
  expect_error "commit_not_found" (fun () ->
      Repository.diff session ~from:(Oid.of_string nowhere)
        ~to_:(oid dir "main"));
  expect_error "commit_not_found" (fun () ->
      Repository.commits session ~from:(oid dir "main")
        ~to_:(Oid.of_string tree));
  expect_error "blob_not_found" (fun () ->
      Repository.blob session (Blob_id.of_string nowhere));
  expect_error "blob_not_found" @@ fun () ->
  Repository.blob session (Blob_id.of_string tree)

let tests =
  [
    case "a modified file has hunks" a_modified_file_has_hunks;
    case "added, deleted and renamed" added_deleted_and_renamed;
    case "a missing newline is marked" a_missing_newline_is_marked;
    case "binary files have no lines" binary_files_have_no_lines;
    case "hunks name their function" hunks_name_their_function;
    case "identical commits have no files" identical_commits_have_no_files;
    case "attributes of files" attributes_of_files;
    case "attributes are the newer commit's" attributes_are_the_newer_commits;
    case "a renamed file has the attributes of each path"
      a_renamed_file_has_the_attributes_of_each_path;
    case "a file has its language" a_file_has_its_language;
    case "commits oldest first" commits_oldest_first;
    case "a blob by id" a_blob_by_id;
    case "unknown objects are errors" unknown_objects_are_errors;
  ]
