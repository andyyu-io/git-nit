open Git_nit
open Types
open Fixtures

let as_you dir f =
  Eio_main.run (fun stdenv ->
      Core.with_env stdenv ~last_migration:Frozen ~dir
        ~actor:(Named (Author.of_string "you"))
        f)

let oid dir rev = Oid.of_string (git_out dir [ "rev-parse"; rev ])
let int = Alcotest.int
let string = Alcotest.string
let strings = Alcotest.(list string)

let expect_error kind f =
  match f () with
  | _ -> Alcotest.failf "expected the error %s" kind
  | exception Error.Error e ->
      Alcotest.(check string) "error kind" kind (Error.kind e)

let subjects = List.map (fun (c : commit) -> c.subject)

let a_commit_by_id () =
  with_repo (fun dir ->
      let c = as_you dir (fun env -> Core.commit env (oid dir "feature")) in
      Alcotest.check string "subject" "change" c.subject;
      Alcotest.check strings "parents"
        [ git_out dir [ "rev-parse"; "main" ] ]
        (List.map Oid.to_string c.parents))

let an_unknown_commit_fails () =
  with_repo (fun dir ->
      expect_error "commit_not_found" (fun () ->
          as_you dir (fun env ->
              Core.commit env (Oid.of_string (String.make 40 'a')))))

let tests =
  let case name f = Alcotest.test_case name `Quick f in
  [
    case "a commit by id" a_commit_by_id;
    case "an unknown commit fails" an_unknown_commit_fails;
  ]
