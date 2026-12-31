open Model
open Review
open Types
open Fixtures

let as_you dir f =
  Eio_main.run @@ fun stdenv ->
  Session.with_open stdenv ~dir:(Path.of_string dir)
    ~actor:(Named { name = Author.of_string "you"; kind = `Person })
    f

let oid dir rev = Oid.of_string (git_out dir [ "rev-parse"; rev ])

let branches dir =
  (as_you dir (fun session -> Branches.list session ())).branches

let int = Alcotest.int
let string = Alcotest.string
let strings = Alcotest.(list string)

let expect_error kind f =
  match f () with
  | _ -> Alcotest.failf "expected the error %s" kind
  | exception Error.Error e ->
      Alcotest.(check string) "error kind" kind (Error.kind e)

(* A branch as "name base +ahead -behind", or "name -" without a base. *)
let summary (b : branch) =
  match b.compared with
  | Some c -> Format.asprintf "%s %s +%d -%d" b.name c.base c.ahead c.behind
  | None -> Format.asprintf "%s -" b.name

let subjects = List.map (fun (c : commit) -> c.subject)

let a_commit_by_id () =
  with_repo @@ fun dir ->
  let c =
    as_you dir (fun session -> Repository.commit session (oid dir "feature"))
  in
  Alcotest.check string "subject" "change" c.subject;
  Alcotest.check strings "parents"
    [ git_out dir [ "rev-parse"; "main" ] ]
    (List.map Oid.to_string c.parents)

let an_unknown_commit_fails () =
  with_repo @@ fun dir ->
  expect_error "commit_not_found" @@ fun () ->
  as_you dir @@ fun session ->
  Repository.commit session (Oid.of_string (String.make 40 'a'))

let branches_are_compared_with_main () =
  with_repo @@ fun dir ->
  sh dir "git checkout -q main";
  write dir "b.txt" "bee later\n";
  sh dir "git commit -q -am later --date='@4102444800 +0000'";
  Alcotest.check strings "newest first"
    [ "main main +0 -0"; "feature main +1 -1" ]
    (List.map summary (branches dir))

let pages_hold_every_branch_once () =
  with_repo @@ fun dir ->
  sh dir "git branch a,b main && git branch topic/x feature";
  let names (page : branch_page) =
    List.map (fun (b : branch) -> b.name) page.branches
  in
  Direction.all
  |> List.iter @@ fun direction ->
     as_you dir @@ fun session ->
     let rec from after =
       let page = Branches.list session ~direction ?after ~limit:1 () in
       names page @ match page.next with None -> [] | next -> from next
     in
     let whole = names (Branches.list session ~direction ()) in
     Alcotest.check int "all" 4 (List.length whole);
     Alcotest.check strings "in pages" whole (from None)

let a_reviewed_branch_is_compared_with_its_base () =
  with_repo @@ fun dir ->
  sh dir "git branch develop main~0";
  let rid =
    as_you dir @@ fun session ->
    (Reviews.request session ~title:"t" ~body:"" ~base:"develop" ()).id
  in
  let feature =
    List.find (fun (b : branch) -> b.name = "feature") (branches dir)
  in
  Alcotest.check string "compared" "feature develop +1 -0" (summary feature);
  Alcotest.check (Alcotest.option int) "review"
    (Some (Review_id.to_int rid))
    (Option.map Review_id.to_int feature.review)

let a_branch_has_its_commits () =
  with_repo @@ fun dir ->
  sh dir "git commit -q --allow-empty -m second";
  let b = as_you dir (fun session -> Branches.show session "feature") in
  Alcotest.check (Alcotest.option strings) "commits"
    (Some [ "change"; "second" ])
    (Option.map subjects b.commits);
  Alcotest.check string "head" "second" b.head.subject;
  Alcotest.check (Alcotest.option int) "no review" None
    (Option.map Review_id.to_int b.review)

let an_unknown_branch_fails () =
  with_repo @@ fun dir ->
  expect_error "branch_not_found" @@ fun () ->
  as_you dir (fun session -> Branches.show session "nope")

let without_a_base_there_is_no_comparison () =
  with_repo @@ fun dir ->
  sh dir "git branch -m main trunk";
  let b = as_you dir (fun session -> Branches.show session "feature") in
  Alcotest.check Alcotest.bool "no comparison" true (Option.is_none b.compared);
  Alcotest.check (Alcotest.option strings) "commits" None
    (Option.map subjects b.commits)

(* [main] is renamed [trunk], which [origin/HEAD] names. *)
let with_trunk f =
  with_repo @@ fun dir ->
  sh dir
    "git branch -m main trunk && git update-ref refs/remotes/origin/trunk \
     trunk && git symbolic-ref refs/remotes/origin/HEAD \
     refs/remotes/origin/trunk";
  f dir

let origins_default_branch_is_the_default_base () =
  with_trunk @@ fun dir ->
  Alcotest.check strings "listed"
    [ "feature trunk +1 -0"; "trunk trunk +0 -0" ]
    (List.sort String.compare (List.map summary (branches dir)));
  as_you dir @@ fun session ->
  let shown = Branches.show session "feature" in
  Alcotest.check (Alcotest.option string) "shown" (Some "trunk")
    (Option.map (fun (c : branch_comparison) -> c.base) shown.compared);
  let review = Reviews.request session ~title:"t" ~body:"" () in
  Alcotest.check string "requested" "trunk" review.base

let a_review_whose_base_is_gone_moves_to_the_default_branch () =
  with_trunk @@ fun dir ->
  sh dir "git checkout -q -b child";
  let rid =
    as_you dir @@ fun session ->
    (Reviews.request session ~title:"t" ~body:"" ~base:"feature" ()).id
  in
  sh dir "git branch -D feature && git commit -q --allow-empty -m more";
  as_you dir @@ fun session ->
  let shown = Reviews.show session rid in
  Alcotest.check string "base" "trunk" shown.base;
  Alcotest.check int "snapshots" 2 (List.length shown.snapshots)

let branch_named dir name =
  List.find (fun (b : branch) -> b.name = name) (branches dir)

let a_stale_base_counts_its_upstream () =
  with_stale_main @@ fun dir ->
  let b = as_you dir (fun session -> Branches.show session "feature") in
  Alcotest.check (Alcotest.option strings) "commits" (Some [ "change" ])
    (Option.map subjects b.commits);
  Alcotest.check string "feature" "feature main +1 -0"
    (summary (branch_named dir "feature"));
  Alcotest.check string "main" "main main +0 -1"
    (summary (branch_named dir "main"))

let unpushed_commits_are_on_the_base () =
  with_repo @@ fun dir ->
  push_main dir;
  sh dir
    "git checkout -q main && git commit -q --allow-empty -m unpushed && git \
     checkout -q feature && git rebase -q main";
  Alcotest.check string "feature" "feature main +1 -0"
    (summary (branch_named dir "feature"))

let a_diverged_base_counts_both_sides () =
  with_stale_main @@ fun dir ->
  sh dir
    "git checkout -q main && git commit -q --allow-empty -m unpushed && git \
     checkout -q feature";
  Alcotest.check string "feature" "feature main +1 -1"
    (summary (branch_named dir "feature"));
  Alcotest.check string "main" "main main +0 -1"
    (summary (branch_named dir "main"));
  let b = as_you dir (fun session -> Branches.show session "feature") in
  Alcotest.check (Alcotest.option strings) "commits" (Some [ "change" ])
    (Option.map subjects b.commits)

let a_base_whose_upstream_is_gone_is_local () =
  with_repo @@ fun dir ->
  push_main dir;
  sh dir "git update-ref -d refs/remotes/origin/main";
  Alcotest.check string "feature" "feature main +1 -0"
    (summary (branch_named dir "feature"))

let a_branch_under_the_base_is_not_the_base () =
  with_repo @@ fun dir ->
  sh dir "git branch -m main main/old";
  Alcotest.check strings "no comparison"
    [ "feature -"; "main/old -" ]
    (List.sort String.compare (List.map summary (branches dir)))

let tests =
  [
    case "a commit by id" a_commit_by_id;
    case "an unknown commit fails" an_unknown_commit_fails;
    case "branches are compared with main" branches_are_compared_with_main;
    case "pages hold every branch once" pages_hold_every_branch_once;
    case "a reviewed branch is compared with its base"
      a_reviewed_branch_is_compared_with_its_base;
    case "a branch has its commits" a_branch_has_its_commits;
    case "an unknown branch fails" an_unknown_branch_fails;
    case "without a base there is no comparison"
      without_a_base_there_is_no_comparison;
    case "origin's default branch is the default base"
      origins_default_branch_is_the_default_base;
    case "a review whose base is gone moves to the default branch"
      a_review_whose_base_is_gone_moves_to_the_default_branch;
    case "a stale base counts its upstream" a_stale_base_counts_its_upstream;
    case "unpushed commits are on the base" unpushed_commits_are_on_the_base;
    case "a diverged base counts both sides" a_diverged_base_counts_both_sides;
    case "a base whose upstream is gone is local"
      a_base_whose_upstream_is_gone_is_local;
    case "a branch under the base is not the base"
      a_branch_under_the_base_is_not_the_base;
  ]
