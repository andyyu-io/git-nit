open Model
open Review
open Types
open Fixtures

let string = Alcotest.string
let strings = Alcotest.(list string)
let int = Alcotest.int

let as_ name dir f =
  Eio_main.run @@ fun stdenv ->
  Session.with_open stdenv ~dir:(Path.of_string dir)
    ~actor:(Named { name = Author.of_string name; kind = `Person })
    f

let details ?(title = "Add sea") ?(base = "main") () =
  Forge.Github.details_of_json
    (`Assoc
       [
         ("number", `Int 7);
         ("url", `String "https://github.com/acme/widgets/pull/7");
         ("title", `String title);
         ("body", `String "Because.");
         ( "author",
           `Assoc [ ("login", `String "octocat"); ("is_bot", `Bool false) ] );
         ("baseRefName", `String base);
       ])

(* A repository whose [origin] has pull request 7, which adds sea.txt to a
   commit of [main] that the repository hasn't fetched. [upstream] is a clone to
   push from, on the pull request's branch. *)
let with_pull_request f =
  with_repo @@ fun dir ->
  Fun.protect ~finally:(fun () -> sh dir "rm -rf \"$PWD-worktrees\"")
  @@ fun () ->
  sh dir
    "git init -q --bare -b main .git/acme/widgets.git && git remote add origin \
     \"$PWD/.git/acme/widgets.git\" && git push -q -u origin main && git clone \
     -q .git/acme/widgets.git .git/upstream";
  let upstream = Filename.concat dir ".git/upstream" in
  sh upstream
    "echo new > merged.txt && git add . && git commit -q -m merged && git push \
     -q origin main && git checkout -q -b theirs && echo sea > sea.txt && git \
     add . && git commit -q -m sea && git push -q origin HEAD:refs/pull/7/head";
  f dir upstream

let check_out ?title ?base dir =
  as_ "you" dir @@ fun session ->
  Pull_requests.check_out session (details ?title ?base ())

let push_commit upstream =
  sh upstream
    "echo more >> sea.txt && git commit -q -am more && git push -q -f origin \
     HEAD:refs/pull/7/head"

let worktree dir = Format.asprintf "%s-worktrees/pr-7" dir
let head dir = git_out dir [ "rev-parse"; "HEAD" ]

let patchset_head (r : review) =
  Oid.to_string (Patchset.latest r.patchsets).head

let error_kind f =
  match f () with
  | _ -> Alcotest.fail "expected an error"
  | exception Error.Error e -> Error.kind e

let opens_a_review_in_its_own_worktree () =
  with_pull_request @@ fun dir upstream ->
  let before = head dir in
  let r = check_out dir in
  Alcotest.check string "author" "octocat" (Author.to_string r.author.name);
  Alcotest.check string "title" "Add sea" r.title;
  Alcotest.check string "branch" "pr/7" r.branch;
  Alcotest.check string "base" "origin/main" r.base;
  Alcotest.(check (option int))
    "number" (Some 7)
    (Option.map (fun (p : pull_request) -> p.number) r.pull_request);
  Alcotest.check string "head" (head upstream) (patchset_head r);
  Alcotest.check string "worktree" (head upstream) (head (worktree dir));
  Alcotest.check string "the checkout is untouched" before (head dir);
  let base = (Patchset.latest r.patchsets).base in
  Alcotest.check string "only its own changes" "sea.txt"
    (git_out dir [ "diff"; "--name-only"; Oid.to_string base; patchset_head r ])

let updates_the_same_review () =
  with_pull_request @@ fun dir upstream ->
  let first = check_out dir in
  push_commit upstream;
  let second = check_out ~title:"Add more sea" dir in
  Alcotest.check int "same review"
    (Review_id.to_int first.id)
    (Review_id.to_int second.id);
  Alcotest.check string "title" "Add more sea" second.title;
  Alcotest.check int "patchsets" 2 (List.length second.patchsets);
  Alcotest.check string "worktree" (head upstream) (head (worktree dir));
  let third = check_out dir in
  Alcotest.check int "nothing new" 2 (List.length third.patchsets)

let follows_a_force_push () =
  with_pull_request @@ fun dir upstream ->
  ignore (check_out dir);
  sh upstream "git commit -q --amend -m rewritten";
  push_commit upstream;
  let r = check_out dir in
  Alcotest.check string "head" (head upstream) (patchset_head r)

let comes_back_after_its_worktree_is_deleted () =
  with_pull_request @@ fun dir upstream ->
  ignore (check_out dir);
  sh dir "rm -rf \"$PWD-worktrees/pr-7\"";
  push_commit upstream;
  ignore (check_out dir);
  Alcotest.check string "worktree" (head upstream) (head (worktree dir))

let keeps_changes_made_in_its_worktree () =
  with_pull_request @@ fun dir upstream ->
  ignore (check_out dir);
  write (worktree dir) "sea.txt" "mine";
  push_commit upstream;
  Alcotest.check string "error" "pull_request_worktree_has_changes"
    (error_kind (fun () -> check_out dir));
  Alcotest.check string "kept" "mine"
    (In_channel.with_open_text
       (Filename.concat (worktree dir) "sea.txt")
       In_channel.input_all)

let keeps_commits_made_on_its_branch () =
  with_pull_request @@ fun dir upstream ->
  ignore (check_out dir);
  sh (worktree dir) "echo mine > mine.txt && git add . && git commit -q -m mine";
  let mine = head (worktree dir) in
  push_commit upstream;
  Alcotest.check string "error" "pull_request_branch_has_commits"
    (error_kind (fun () -> check_out dir));
  Alcotest.check string "kept" mine (head (worktree dir))

let needs_its_repositorys_remote () =
  with_repo @@ fun dir ->
  Alcotest.check string "error" "no_remote_for_pull_request"
    (error_kind (fun () -> check_out dir))

let takes_a_base_with_no_local_branch () =
  with_pull_request @@ fun dir upstream ->
  sh upstream "git push -q origin main:release/1";
  let r = check_out ~base:"release/1" dir in
  Alcotest.check string "base" "origin/release/1" r.base

let nothing_can_be_published () =
  with_pull_request @@ fun dir _ ->
  let r = check_out dir in
  as_ "you" dir @@ fun session ->
  let read_only name f =
    Alcotest.check string name "pull_request_read_only" (error_kind f)
  in
  read_only "comment" (fun () ->
      ignore
        (Drafts.comment session r.id
           {
             path = Path.of_string "sea.txt";
             side = `New;
             lines = lines 1 1;
             body = "why?";
             suggestion = None;
           }));
  read_only "submit" (fun () ->
      ignore (Drafts.submit session r.id `Approve ~body:None));
  Alcotest.check int "verdicts" 0
    (List.length (Reviews.show session r.id).verdicts)

let matches_remotes_to_repositories () =
  let at path =
    List.filter @@ fun url ->
    Forge.Repository_path.(is_at ~url (of_string path))
  in
  let matching =
    [
      "https://github.com/acme/widgets.git";
      "git@github.com:Acme/Widgets.git";
      "ssh://git@github.com/acme/widgets";
      "git@github-work:acme/widgets.git";
    ]
  in
  let others = [ "git@github.com:other/widgets.git"; "widgets"; "" ] in
  Alcotest.check strings "acme/widgets" matching
    (at "acme/widgets" (matching @ others));
  let nested = "git@gitlab.com:acme/tools/widgets.git" in
  Alcotest.check strings "a nested group" [ nested ]
    (at "acme/tools/widgets" (nested :: matching))

let tests =
  [
    case "opens a review in its own worktree" opens_a_review_in_its_own_worktree;
    case "updates the same review" updates_the_same_review;
    case "follows a force push" follows_a_force_push;
    case "comes back after its worktree is deleted"
      comes_back_after_its_worktree_is_deleted;
    case "keeps changes made in its worktree" keeps_changes_made_in_its_worktree;
    case "keeps commits made on its branch" keeps_commits_made_on_its_branch;
    case "needs its repository's remote" needs_its_repositorys_remote;
    case "takes a base with no local branch" takes_a_base_with_no_local_branch;
    case "nothing can be published" nothing_can_be_published;
    case "matches remotes to repositories" matches_remotes_to_repositories;
  ]
