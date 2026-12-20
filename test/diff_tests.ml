open Git_nit
open Types
open Fixtures

let in_repo dir f =
  Eio_main.run (fun stdenv ->
      Core.with_env stdenv ~last_migration:Frozen ~dir
        ~actor:(Named (Author.of_string "you"))
        f)

let oid dir rev = Oid.of_string (git_out dir [ "rev-parse"; rev ])
let strings = Alcotest.(list string)

let expect_error kind f =
  match f () with
  | _ -> Alcotest.failf "expected the error %s" kind
  | exception Error.Error e ->
      Alcotest.(check string) "error kind" kind (Error.kind e)

(* main to feature, in the fixture *)
let diff_of dir =
  in_repo dir (fun env ->
      Core.diff env ~from:(oid dir "main") ~to_:(oid dir "feature"))

let eol (no_newline : bool) = if no_newline then "$" else ""

let line : diff_line -> string = function
  | `Context l ->
      Format.asprintf " %d %d %s%s" l.old l.new_ l.text (eol l.no_newline)
  | `Added l -> Format.asprintf "+%d %s%s" l.n l.text (eol l.no_newline)
  | `Deleted l -> Format.asprintf "-%d %s%s" l.n l.text (eol l.no_newline)

let hunk (h : hunk) =
  Format.asprintf "@@@@ -%d,%d +%d,%d @@@@ %s" h.old_start h.old_count
    h.new_start h.new_count h.heading
  :: List.map line h.lines

let changes (f : file_diff) =
  match f.changes with
  | `Text hunks -> List.concat_map hunk hunks
  | `Binary -> [ "binary" ]

let status (f : file_diff) =
  match f.status with
  | `Added -> "added"
  | `Deleted -> "deleted"
  | `Modified -> "modified"
  | `Renamed -> "renamed"
  | `Copied -> "copied"
  | `Type_changed -> "type_changed"

let path_of = function Some (v : file_version) -> v.path | None -> "-"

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
  with_repo (fun dir ->
      let f = only_file (diff_of dir) in
      Alcotest.check Alcotest.string "file" "modified a.txt a.txt" (summary f);
      Alcotest.check strings "lines"
        [
          "@@ -1,3 +1,4 @@ ";
          " 1 1 one";
          "-2 two";
          "+2 two changed";
          " 3 3 three";
          "+4 four";
        ]
        (changes f))

let added_deleted_and_renamed () =
  with_repo (fun dir ->
      commit dir "files" (fun () ->
          sh dir "git mv b.txt 'moved é.txt'";
          write dir "new file.txt" "new\n";
          sh dir "chmod +x 'new file.txt'";
          sh dir "git rm -q a.txt");
      let d = diff_of dir in
      Alcotest.check strings "files"
        [
          "deleted a.txt -"; "renamed b.txt moved é.txt"; "added - new file.txt";
        ]
        (List.map summary d.files);
      match d.files with
      | [ deleted; renamed; added ] ->
          Alcotest.check strings "deleted"
            [ "@@ -1,3 +0,0 @@ "; "-1 one"; "-2 two"; "-3 three" ]
            (changes deleted);
          Alcotest.check strings "added"
            [ "@@ -0,0 +1,1 @@ "; "+1 new" ]
            (changes added);
          Alcotest.(check bool)
            "executable" true
            (match added.new_ with
            | Some { mode = `Executable; _ } -> true
            | Some _ | None -> false);
          Alcotest.(check (option int))
            "similarity" (Some 100) renamed.similarity;
          Alcotest.check strings "no lines" [] (changes renamed)
      | _ -> Alcotest.fail "expected three files")

let a_missing_newline_is_marked () =
  with_repo (fun dir ->
      commit dir "no newline" (fun () -> write dir "b.txt" "bee\nsting");
      let d =
        in_repo dir (fun env ->
            Core.diff env ~from:(oid dir "feature~1") ~to_:(oid dir "feature"))
      in
      Alcotest.check strings "lines"
        [ "@@ -1,1 +1,2 @@ "; " 1 1 bee"; "+2 sting$" ]
        (changes (only_file d)))

let binary_files_have_no_lines () =
  with_repo (fun dir ->
      commit dir "binary" (fun () -> write dir "b.bin" "\000\001\002");
      let d =
        in_repo dir (fun env ->
            Core.diff env ~from:(oid dir "feature~1") ~to_:(oid dir "feature"))
      in
      Alcotest.check strings "changes" [ "binary" ] (changes (only_file d)))

let hunks_name_their_function () =
  with_repo (fun dir ->
      let body n =
        String.concat "" (List.init n (fun i -> Format.asprintf "  x%d;\n" i))
      in
      commit dir "c" (fun () ->
          write dir "m.c" (Format.asprintf "int main() {\n%s}\n" (body 10)));
      commit dir "c2" (fun () ->
          write dir "m.c"
            (Format.asprintf "int main() {\n%s  y;\n}\n" (body 10)));
      let d =
        in_repo dir (fun env ->
            Core.diff env ~from:(oid dir "feature~1") ~to_:(oid dir "feature"))
      in
      match (only_file d).changes with
      | `Text [ h ] ->
          Alcotest.(check string) "heading" "int main() {" h.heading
      | `Text _ | `Binary -> Alcotest.fail "expected one hunk")

let identical_commits_have_no_files () =
  with_repo (fun dir ->
      let d =
        in_repo dir (fun env ->
            Core.diff env ~from:(oid dir "feature") ~to_:(oid dir "feature"))
      in
      Alcotest.(check int) "files" 0 (List.length d.files))

let commits_oldest_first () =
  with_repo (fun dir ->
      commit dir "second\n\nwith a body\n" (fun () -> write dir "c.txt" "c\n");
      let cs =
        in_repo dir (fun env ->
            Core.commits env ~from:(oid dir "main") ~to_:(oid dir "feature"))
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
      | _ -> Alcotest.fail "expected two commits")

let a_blob_by_id () =
  with_repo (fun dir ->
      let f = only_file (diff_of dir) in
      match f.new_ with
      | Some v ->
          Alcotest.(check string)
            "contents" "one\ntwo changed\nthree\nfour\n"
            (in_repo dir (fun env -> Core.blob env v.blob))
      | None -> Alcotest.fail "expected a new side")

let unknown_objects_are_errors () =
  with_repo (fun dir ->
      let nowhere = String.make 40 'a' in
      let tree = git_out dir [ "rev-parse"; "main^{tree}" ] in
      in_repo dir (fun env ->
          expect_error "commit_not_found" (fun () ->
              Core.diff env ~from:(Oid.of_string nowhere) ~to_:(oid dir "main"));
          expect_error "commit_not_found" (fun () ->
              Core.commits env ~from:(oid dir "main") ~to_:(Oid.of_string tree));
          expect_error "blob_not_found" (fun () ->
              Core.blob env (Blob_id.of_string nowhere));
          expect_error "blob_not_found" (fun () ->
              Core.blob env (Blob_id.of_string tree))))

let tests =
  let case name f = Alcotest.test_case name `Quick f in
  [
    case "a modified file has hunks" a_modified_file_has_hunks;
    case "added, deleted and renamed" added_deleted_and_renamed;
    case "a missing newline is marked" a_missing_newline_is_marked;
    case "binary files have no lines" binary_files_have_no_lines;
    case "hunks name their function" hunks_name_their_function;
    case "identical commits have no files" identical_commits_have_no_files;
    case "commits oldest first" commits_oldest_first;
    case "a blob by id" a_blob_by_id;
    case "unknown objects are errors" unknown_objects_are_errors;
  ]
