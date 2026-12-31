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

(* What GitHub says of pull request 7, whose head is [head]. *)

let person login : Yojson.Safe.t =
  `Assoc [ ("login", `String login); ("__typename", `String "User") ]

let github ?(title = "Add sea") ?(base = "main") ?(state = "OPEN")
    ?(base_oid = String.make 40 'b') ?(threads = []) ?(reviews = [])
    ?(comments = []) ?(is_ours = false) ?(has_closing = true) head :
    Yojson.Safe.t =
  let closing : Yojson.Safe.t =
    match state with
    | _ when not has_closing -> `List []
    | "OPEN" -> `List []
    | _ ->
        `List
          [
            `Assoc
              [
                ("actor", person "hubot");
                ("createdAt", `String "2026-01-05T00:00:00Z");
              ];
          ]
  in
  `Assoc
    [
      ("number", `Int 7);
      ("url", `String "https://github.com/acme/widgets/pull/7");
      ("createdAt", `String "2026-01-01T00:00:00Z");
      ( "closedAt",
        match state with "OPEN" -> `Null | _ -> `String "2026-01-05T00:00:00Z"
      );
      ("baseRepository", `Assoc [ ("nameWithOwner", `String "acme/widgets") ]);
      ("title", `String title);
      ("body", `String "Because.");
      ("state", `String state);
      ("viewerDidAuthor", `Bool is_ours);
      ("author", person "octocat");
      ("baseRefName", `String base);
      ("baseRefOid", `String base_oid);
      ("headRefOid", `String head);
      ("reviewDecision", `Null);
      ("timelineItems", `Assoc [ ("nodes", closing) ]);
      ("reviewThreads", `List threads);
      ("reviews", `List reviews);
      ("comments", `List comments);
    ]

let review ?(state = "COMMENTED") ?(author = "carol") ?(body = "")
    ?(is_ours = false) ?commit id at : Yojson.Safe.t =
  `Assoc
    [
      ("id", `String id);
      ("viewerDidAuthor", `Bool is_ours);
      ("author", person author);
      ("body", `String body);
      ("state", `String state);
      ("submittedAt", `String at);
      ( "commit",
        match commit with
        | Some oid -> `Assoc [ ("oid", `String oid) ]
        | None -> `Null );
    ]

let comment ?(review_state = "COMMENTED") ?review ?(body = "why?") ~hunk ~commit
    id at : Yojson.Safe.t =
  `Assoc
    [
      ("fullDatabaseId", `String (string_of_int id));
      ("viewerDidAuthor", `Bool false);
      ("author", person "carol");
      ("body", `String body);
      ("createdAt", `String at);
      ("diffHunk", `String hunk);
      ("originalCommit", `Assoc [ ("oid", `String commit) ]);
      ( "pullRequestReview",
        match review with
        | Some id ->
            `Assoc [ ("id", `String id); ("state", `String review_state) ]
        | None -> `Null );
    ]

let thread ?(id = "T1") ?(can_change = true) ?(side = "RIGHT")
    ?(is_resolved = false) ?line ?(start = `Null) ?(start_side = side) ~path
    comments : Yojson.Safe.t =
  `Assoc
    [
      ("id", `String id);
      ("isResolved", `Bool is_resolved);
      ("viewerCanResolve", `Bool can_change);
      ("viewerCanUnresolve", `Bool can_change);
      ("path", `String path);
      ("diffSide", `String side);
      ("originalLine", match line with Some n -> `Int n | None -> `Null);
      ("originalStartLine", start);
      ("startDiffSide", `String start_side);
      ("comments", `List comments);
    ]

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

let head dir = git_out dir [ "rev-parse"; "HEAD" ]

let check_out_json dir json =
  as_ "you" dir @@ fun session -> Pull_requests.check_out session `Github json

(* Check pull request 7 out as GitHub has it when its head is [upstream]'s. *)
let check_out ?title ?base dir upstream =
  check_out_json dir (github ?title ?base (head upstream))

let push_commit upstream =
  sh upstream
    "echo more >> sea.txt && git commit -q -am more && git push -q -f origin \
     HEAD:refs/pull/7/head"

let worktree dir = Format.asprintf "%s-worktrees/pr-7" dir

let patchset_head (r : Types.review) =
  Oid.to_string (Patchset.latest r.patchsets).head

let error_kind f =
  match f () with
  | _ -> Alcotest.fail "expected an error"
  | exception Error.Error e -> Error.kind e

let opens_a_review_in_its_own_worktree () =
  with_pull_request @@ fun dir upstream ->
  let before = head dir in
  let r = check_out dir upstream in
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
  let first = check_out dir upstream in
  push_commit upstream;
  let second = check_out ~title:"Add more sea" dir upstream in
  Alcotest.check int "same review"
    (Review_id.to_int first.id)
    (Review_id.to_int second.id);
  Alcotest.check string "title" "Add more sea" second.title;
  Alcotest.check int "patchsets" 2 (List.length second.patchsets);
  Alcotest.check string "worktree" (head upstream) (head (worktree dir));
  let third = check_out dir upstream in
  Alcotest.check int "nothing new" 2 (List.length third.patchsets)

let follows_a_force_push () =
  with_pull_request @@ fun dir upstream ->
  ignore (check_out dir upstream);
  sh upstream "git commit -q --amend -m rewritten";
  push_commit upstream;
  let r = check_out dir upstream in
  Alcotest.check string "head" (head upstream) (patchset_head r)

let comes_back_after_its_worktree_is_deleted () =
  with_pull_request @@ fun dir upstream ->
  ignore (check_out dir upstream);
  sh dir "rm -rf \"$PWD-worktrees/pr-7\"";
  push_commit upstream;
  ignore (check_out dir upstream);
  Alcotest.check string "worktree" (head upstream) (head (worktree dir))

let keeps_changes_made_in_its_worktree () =
  with_pull_request @@ fun dir upstream ->
  ignore (check_out dir upstream);
  write (worktree dir) "sea.txt" "mine";
  push_commit upstream;
  Alcotest.check string "error" "pull_request_worktree_has_changes"
    (error_kind (fun () -> check_out dir upstream));
  Alcotest.check string "kept" "mine"
    (In_channel.with_open_text
       (Filename.concat (worktree dir) "sea.txt")
       In_channel.input_all)

let keeps_commits_made_on_its_branch () =
  with_pull_request @@ fun dir upstream ->
  ignore (check_out dir upstream);
  sh (worktree dir) "echo mine > mine.txt && git add . && git commit -q -m mine";
  let mine = head (worktree dir) in
  push_commit upstream;
  Alcotest.check string "error" "pull_request_branch_has_commits"
    (error_kind (fun () -> check_out dir upstream));
  Alcotest.check string "kept" mine (head (worktree dir))

let needs_its_repositorys_remote () =
  with_repo @@ fun dir ->
  Alcotest.check string "error" "no_remote_for_pull_request"
    (error_kind (fun () -> check_out dir dir))

let takes_a_base_with_no_local_branch () =
  with_pull_request @@ fun dir upstream ->
  sh upstream "git push -q origin main:release/1";
  let r = check_out ~base:"release/1" dir upstream in
  Alcotest.check string "base" "origin/release/1" r.base

(* What is published there *)

let show dir (r : Types.review) =
  as_ "you" dir @@ fun session -> Reviews.show session r.id

let sea_hunk = "@@ -0,0 +1 @@\n+sea"

let shows_a_thread () =
  with_pull_request @@ fun dir upstream ->
  let commit = head upstream in
  let r =
    github commit
      ~reviews:
        [
          review "R1" "2026-01-02T00:00:00Z" ~commit ~body:"Some thoughts";
          review "R2" "2026-01-03T00:00:00Z" ~commit;
        ]
      ~threads:
        [
          thread ~path:"sea.txt" ~line:1 ~is_resolved:true
            [
              comment 11 "2026-01-02T00:00:00Z" ~review:"R1" ~hunk:sea_hunk
                ~commit;
              comment 12 "2026-01-03T00:00:00Z" ~review:"R2" ~hunk:sea_hunk
                ~commit ~body:"see";
            ];
        ]
    |> check_out_json dir |> show dir
  in
  let t = List.hd r.threads in
  Alcotest.check string "quoted" "sea" t.quoted;
  Alcotest.check string "state" "resolved" (Thread_state.to_string t.state);
  Alcotest.(check (option int))
    "patchset" (Some 1)
    (Option.map Patchset_no.to_int t.patchset);
  Alcotest.check strings "comments" [ "why?"; "see" ]
    (List.map (fun (c : comment) -> c.body) t.comments);
  Alcotest.(check (list int))
    "each batch's comments" [ 1; 1 ]
    (r.batches
    |> List.map @@ fun (b : batch) ->
       b.threads
       |> List.concat_map (fun (c : thread_change) -> c.comments)
       |> List.length)

let anchor_line (t : Types.thread) =
  match t.anchor with
  | `Current l -> Format.asprintf "current %a" Line.pp l.line_start
  | `Modified l -> Format.asprintf "modified %a" Line.pp l.line_start
  | `Outdated -> "outdated"

let with_thread_on ?side ~path ~line ~hunk commit head =
  github head
    ~reviews:[ review "R1" "2026-01-02T00:00:00Z" ~commit ]
    ~threads:
      [
        thread ?side ~path ~line
          [ comment 11 "2026-01-02T00:00:00Z" ~review:"R1" ~hunk ~commit ];
      ]

(* The thread is on a commit that was force-pushed away before the pull request
   was checked out here. *)
let follows_a_thread_from_an_unseen_commit () =
  with_pull_request @@ fun dir upstream ->
  let old = head upstream in
  sh upstream
    "printf 'first\\nsea\\n' > sea.txt && git commit -q -a --amend -m again && \
     git push -q -f origin HEAD:refs/pull/7/head";
  let r =
    with_thread_on ~path:"sea.txt" ~line:1 ~hunk:sea_hunk old (head upstream)
    |> check_out_json dir |> show dir
  in
  let t = List.hd r.threads in
  Alcotest.check string "anchor" "current 2" (anchor_line t);
  Alcotest.check string "commit" old (Oid.to_string t.commit);
  Alcotest.(check bool) "no patchset" true (Option.is_none t.patchset)

let follows_a_thread_on_the_old_side () =
  with_pull_request @@ fun dir upstream ->
  sh upstream
    "printf 'one\\nthree\\n' > a.txt && git commit -q -am less && git push -q \
     origin HEAD:refs/pull/7/head";
  let commit = head upstream in
  let r =
    with_thread_on ~side:"LEFT" ~path:"a.txt" ~line:2
      ~hunk:"@@ -1,3 +1,2 @@\n one\n-two" commit commit
    |> check_out_json dir |> show dir
  in
  let t = List.hd r.threads in
  Alcotest.check string "quoted" "two" t.quoted;
  Alcotest.check string "anchor" "current 2" (anchor_line t)

let a_thread_on_a_lost_commit_is_outdated () =
  with_pull_request @@ fun dir upstream ->
  let lost = String.make 40 'a' in
  let r =
    with_thread_on ~path:"sea.txt" ~line:1 ~hunk:sea_hunk lost (head upstream)
    |> check_out_json dir |> show dir
  in
  Alcotest.check string "anchor" "outdated" (anchor_line (List.hd r.threads))

let leaves_out_what_is_pending () =
  with_pull_request @@ fun dir upstream ->
  let commit = head upstream in
  let r =
    github commit
      ~reviews:[ review "R1" "2026-01-02T00:00:00Z" ~state:"PENDING" ~commit ]
      ~threads:
        [
          thread ~path:"sea.txt" ~line:1
            [
              comment 11 "2026-01-02T00:00:00Z" ~review:"R1"
                ~review_state:"PENDING" ~hunk:sea_hunk ~commit;
            ];
        ]
    |> check_out_json dir |> show dir
  in
  Alcotest.check int "threads" 0 (List.length r.threads);
  Alcotest.check int "batches" 0 (List.length r.batches)

let shows_comments_that_are_on_no_lines () =
  with_pull_request @@ fun dir upstream ->
  let commit = head upstream in
  let r =
    github commit
      ~reviews:[ review "R1" "2026-01-02T00:00:00Z" ~commit ]
      ~comments:
        [ comment 21 "2026-01-04T00:00:00Z" ~hunk:"" ~commit ~body:"Nice." ]
      ~threads:
        [
          thread ~path:"sea.txt"
            [
              comment 11 "2026-01-02T00:00:00Z" ~review:"R1" ~hunk:"" ~commit
                ~body:"Rename it?";
            ];
        ]
    |> check_out_json dir |> show dir
  in
  Alcotest.check int "threads" 0 (List.length r.threads);
  Alcotest.check strings "notes"
    [ "On `sea.txt`:\n\nRename it?"; "Nice." ]
    (List.filter_map
       (fun (b : batch) ->
         Option.map (fun (c : review_comment) -> c.body) b.comment)
       r.batches);
  Alcotest.(check (list (pair int (option int))))
    "each a review comment of its batch"
    [ (1, Some 2); (2, Some 3) ]
    (r.comments
    |> List.map @@ fun (c : review_comment) ->
       (Review_comment_no.to_int c.n, Option.map Batch_no.to_int c.batch))

let review_state (r : review_detail) =
  Review_state_kind.to_string (Review_state.kind r.state)

let takes_its_state_from_the_verdicts () =
  with_pull_request @@ fun dir upstream ->
  let commit = head upstream in
  let state_after reviews =
    github commit ~reviews |> check_out_json dir |> show dir |> review_state
  in
  let approval = review "R1" "2026-01-02T00:00:00Z" ~state:"APPROVED" ~commit in
  Alcotest.check string "approved" "approved" (state_after [ approval ]);
  Alcotest.check string "someone else asks for changes" "open"
    (state_after
       [
         approval;
         review "R2" "2026-01-03T00:00:00Z" ~author:"dan"
           ~state:"CHANGES_REQUESTED" ~commit;
       ]);
  let dismissed =
    [ review "R1" "2026-01-02T00:00:00Z" ~state:"DISMISSED" ~commit ]
  in
  Alcotest.check string "dismissed" "open" (state_after dismissed);
  let r = github commit ~reviews:dismissed |> check_out_json dir |> show dir in
  Alcotest.(check bool) "says so" true (List.hd r.batches).dismissed

let update dir (r : Types.review) json =
  as_ "you" dir @@ fun session -> Pull_requests.update session r.id `Github json

let closes_when_the_pull_request_does () =
  with_pull_request @@ fun dir upstream ->
  let r = check_out dir upstream in
  update dir r (github (head upstream) ~state:"MERGED");
  match (show dir r).state with
  | `Closed { by; at = _ } ->
      Alcotest.check string "by" "hubot" (Author.to_string by.name)
  | `Open | `Approved -> Alcotest.fail "expected it closed"

(* Merge pull request 7 with a merge commit, so that its head is on [main] too;
   where [main] was before. *)
let merge upstream =
  let before = git_out upstream [ "rev-parse"; "main" ] in
  sh upstream
    "git checkout -q main && git merge -q --no-ff -m merge theirs && git push \
     -q origin main && git checkout -q theirs";
  before

let changed_files dir (r : review_detail) =
  let p = Patchset.latest r.patchsets in
  git_out dir
    [ "diff"; "--name-only"; Oid.to_string p.base; Oid.to_string p.head ]

let one_merged_already_stays_open_to_read () =
  with_pull_request @@ fun dir upstream ->
  let base_oid = merge upstream in
  let r =
    github (head upstream) ~state:"MERGED" ~base_oid
    |> check_out_json dir |> show dir
  in
  Alcotest.check string "state" "open" (review_state r);
  Alcotest.check string "changed" "sea.txt" (changed_files dir r)

let commits_pushed_just_before_a_merge_keep_their_diff () =
  with_pull_request @@ fun dir upstream ->
  let r = check_out dir upstream in
  push_commit upstream;
  let base_oid = merge upstream in
  update dir r (github (head upstream) ~state:"MERGED" ~base_oid);
  let r = show dir r in
  Alcotest.check int "patchsets" 2 (List.length r.patchsets);
  Alcotest.check string "state" "closed" (review_state r);
  Alcotest.check string "changed" "sea.txt" (changed_files dir r)

(* As after an upgrade that asks the forge for more. *)
let a_copy_in_another_format_is_read_again () =
  with_pull_request @@ fun dir upstream ->
  let commit = head upstream in
  let json =
    with_thread_on ~path:"sea.txt" ~line:1 ~hunk:sea_hunk commit commit
  in
  let r = check_out_json dir json in
  sh dir
    {|sqlite3 .git/git-nit.db "UPDATE mirrors SET format = 'old', contents = '{}'"|};
  Alcotest.check int "not read" 0 (List.length (show dir r).threads);
  update dir r json;
  Alcotest.check int "read again" 1 (List.length (show dir r).threads)

let events dir =
  as_ "you" dir @@ fun session ->
  (Events.since session (Event_seq.of_int 0) ~limit:100).events |> List.length

let an_update_with_nothing_new_is_no_event () =
  with_pull_request @@ fun dir upstream ->
  let r = check_out dir upstream in
  let before = events dir in
  update dir r (github (head upstream));
  Alcotest.check int "nothing new" before (events dir);
  update dir r (github (head upstream) ~title:"Another");
  Alcotest.check int "a new title" (before + 1) (events dir)

let an_update_brings_new_commits () =
  with_pull_request @@ fun dir upstream ->
  let r = check_out dir upstream in
  push_commit upstream;
  update dir r (github (head upstream));
  Alcotest.check int "patchsets" 2 (List.length (show dir r).patchsets);
  Alcotest.check string "worktree" (head upstream) (head (worktree dir))

let an_update_reads_threads_despite_local_changes () =
  with_pull_request @@ fun dir upstream ->
  let r = check_out dir upstream in
  let commit = head upstream in
  write (worktree dir) "sea.txt" "mine";
  push_commit upstream;
  Alcotest.check string "error" "pull_request_worktree_has_changes"
    (error_kind (fun () ->
         update dir r
           (with_thread_on ~path:"sea.txt" ~line:1 ~hunk:sea_hunk commit
              (head upstream))));
  let r = show dir r in
  Alcotest.check int "threads" 1 (List.length r.threads);
  Alcotest.check int "patchsets" 1 (List.length r.patchsets)

let a_review_closed_here_stays_closed () =
  with_pull_request @@ fun dir upstream ->
  let r = check_out dir upstream in
  as_ "you" dir (fun session -> ignore (Reviews.close session r.id));
  update dir r (github (head upstream) ~title:"Another");
  Alcotest.check string "state" "closed" (review_state (show dir r));
  Alcotest.check string "title" "Add sea" (show dir r).title

let closes_without_a_closing_event () =
  with_pull_request @@ fun dir upstream ->
  let r = check_out dir upstream in
  update dir r (github (head upstream) ~state:"CLOSED" ~has_closing:false);
  match (show dir r).state with
  | `Closed { by; at = _ } ->
      Alcotest.check string "by" "ghost" (Author.to_string by.name)
  | `Open | `Approved -> Alcotest.fail "expected it closed"

let closes_though_the_copy_was_in_another_format () =
  with_pull_request @@ fun dir upstream ->
  let r = check_out dir upstream in
  sh dir
    {|sqlite3 .git/git-nit.db "UPDATE mirrors SET format = 'old', contents = '{}'"|};
  update dir r (github (head upstream) ~state:"MERGED");
  Alcotest.check string "state" "closed" (review_state (show dir r))

(* One that git tracks no version of, ignored or not. *)
let keeps_an_untracked_file name () =
  with_pull_request @@ fun dir upstream ->
  let r = check_out dir upstream in
  let worktree = worktree dir in
  sh dir "echo ignored.txt >> .git/info/exclude";
  write worktree name "mine";
  sh upstream
    (Format.asprintf
       "echo theirs > %s && git add -f %s && git commit -q -m theirs && git \
        push -q origin HEAD:refs/pull/7/head"
       name name);
  Alcotest.check string "error" "git_failed"
    (error_kind (fun () -> update dir r (github (head upstream))));
  Alcotest.check string "the file" "mine"
    (In_channel.with_open_text
       (Filename.concat worktree name)
       In_channel.input_all)

let updates_beside_another_branch_in_its_worktree () =
  with_pull_request @@ fun dir upstream ->
  let r = check_out dir upstream in
  sh (worktree dir) "git switch -q -c mine";
  push_commit upstream;
  update dir r (github (head upstream));
  Alcotest.check int "patchsets" 2 (List.length (show dir r).patchsets);
  Alcotest.check string "still on" "mine"
    (git_out (worktree dir) [ "branch"; "--show-current" ]);
  sh upstream
    "git commit -q --amend -m again && git push -q -f origin \
     HEAD:refs/pull/7/head";
  update dir r (github (head upstream));
  Alcotest.check int "after a force push" 3 (List.length (show dir r).patchsets)

let follows_a_change_of_base () =
  with_pull_request @@ fun dir upstream ->
  let r = check_out dir upstream in
  sh upstream "git push -q origin main~1:refs/heads/older";
  update dir r (github (head upstream) ~base:"older");
  let r = show dir r in
  Alcotest.check string "base" "origin/older" r.base;
  Alcotest.check int "patchsets" 2 (List.length r.patchsets);
  Alcotest.check string "changed" "merged.txt\nsea.txt" (changed_files dir r)

(* While git can't reach [origin], though GitHub answers. *)
let unreachable dir f =
  sh dir "mv .git/acme .git/away";
  Fun.protect ~finally:(fun () -> sh dir "mv .git/away .git/acme") f

let follows_a_change_of_base_once_it_can_be_fetched () =
  with_pull_request @@ fun dir upstream ->
  let r = check_out dir upstream in
  sh upstream "git push -q origin main~1:refs/heads/older";
  let retargeted = github (head upstream) ~base:"older" in
  Alcotest.check string "error" "git_failed"
    (error_kind (fun () -> unreachable dir @@ fun () -> update dir r retargeted));
  Alcotest.check string "not yet" "origin/main" (show dir r).base;
  update dir r retargeted;
  let r = show dir r in
  Alcotest.check string "base" "origin/older" r.base;
  Alcotest.check int "patchsets" 2 (List.length r.patchsets)

let opens_a_closed_one_whose_base_is_gone () =
  with_pull_request @@ fun dir upstream ->
  let base_oid = git_out upstream [ "rev-parse"; "main" ] in
  let r =
    github (head upstream) ~state:"CLOSED" ~base:"gone" ~base_oid
    |> check_out_json dir |> show dir
  in
  Alcotest.check string "changed" "sea.txt" (changed_files dir r)

let places_a_thread_across_sides_on_its_last_line () =
  with_pull_request @@ fun dir upstream ->
  let commit = head upstream in
  let r =
    github commit
      ~reviews:[ review "R1" "2026-01-02T00:00:00Z" ~commit ]
      ~threads:
        [
          thread ~path:"sea.txt" ~line:1 ~start:(`Int 9) ~start_side:"LEFT"
            [
              comment 11 "2026-01-02T00:00:00Z" ~review:"R1" ~hunk:sea_hunk
                ~commit;
            ];
        ]
    |> check_out_json dir |> show dir
  in
  let t = List.hd r.threads in
  Alcotest.check string "quoted" "sea" t.quoted;
  Alcotest.check int "start" 1 (Line.to_one_based t.line_start)

(* Writing. What reaches GitHub is tested in e2e/. *)

let new_thread ?(path = "sea.txt") ?(side = `New) first last : New_thread.t =
  {
    path = Path.of_string path;
    side;
    lines = lines first last;
    body = "why?";
    suggestion = None;
  }

let a_comment_alone_needs_a_review () =
  with_pull_request @@ fun dir upstream ->
  let r = check_out dir upstream in
  as_ "you" dir @@ fun session ->
  Alcotest.check string "refused" "pull_request_comment_needs_review"
    (error_kind (fun () ->
         ignore (Reviews.comment session r.id ~body:"Nice." : review_comment)));
  Alcotest.check int "kept" 0 (List.length (Reviews.show session r.id).comments)

let only_a_person_can_write () =
  with_pull_request @@ fun dir upstream ->
  let r = check_out dir upstream in
  Eio_main.run @@ fun stdenv ->
  Session.with_open stdenv ~dir:(Path.of_string dir)
    ~actor:(Named { name = Author.of_string "bot"; kind = `Agent })
  @@ fun session ->
  let refused name f =
    Alcotest.check string name "pull_request_person_only" (error_kind f)
  in
  refused "comment" (fun () ->
      ignore (Drafts.comment session r.id (new_thread 1 1)));
  refused "submit" (fun () ->
      ignore (Drafts.submit session r.id `Comment ~body:(Some "hi")));
  Alcotest.check int "verdicts" 0
    (List.length (Reviews.show session r.id).verdicts)

let verdicts dir r = List.map Verdict.to_string (show dir r).verdicts

let nobody_approves_their_own () =
  with_pull_request @@ fun dir upstream ->
  let r = check_out dir upstream in
  Alcotest.check strings "someone else's"
    [ "comment"; "approve"; "request_changes" ]
    (verdicts dir r);
  update dir r (github (head upstream) ~is_ours:true);
  Alcotest.check strings "ours" [ "comment" ] (verdicts dir r);
  as_ "you" dir @@ fun session ->
  Alcotest.check string "error" "reviewer_only"
    (error_kind (fun () -> Drafts.submit session r.id `Approve ~body:None))

(* Pull request 7 also changes the second line of a file of ten. *)
let comments_only_on_what_the_diff_shows () =
  with_pull_request @@ fun dir upstream ->
  sh upstream
    "git checkout -q main && seq 10 > ten.txt && git add . && git commit -q -m \
     ten && git push -q origin main && git checkout -q theirs && git merge -q \
     main && sed -i.bak s/^2$/two/ ten.txt && git commit -q -m two ten.txt && \
     git push -q origin HEAD:refs/pull/7/head";
  let r = check_out dir upstream in
  as_ "you" dir @@ fun session ->
  let comment t = ignore (Drafts.comment session r.id t) in
  comment (new_thread ~path:"ten.txt" 1 5);
  comment (new_thread ~path:"ten.txt" ~side:`Old 2 2);
  let refused name t =
    Alcotest.check string name "lines_not_in_diff"
      (error_kind (fun () -> comment t))
  in
  refused "past the context" (new_thread ~path:"ten.txt" 6 6);
  refused "partly past it" (new_thread ~path:"ten.txt" 5 6);
  refused "a file that isn't changed" (new_thread ~path:"b.txt" 1 1)

(* By GitHub's word, as nobody here goes by their login. *)
let knows_your_own_reviews () =
  with_pull_request @@ fun dir upstream ->
  let commit = head upstream in
  let r =
    github commit
      ~reviews:
        [
          review "R1" "2026-01-02T00:00:00Z" ~commit ~is_ours:true;
          review "R2" "2026-01-03T00:00:00Z" ~commit ~author:"you";
        ]
    |> check_out_json dir |> show dir
  in
  Alcotest.(check (list bool))
    "yours" [ true; false ]
    (List.map (fun (b : batch) -> b.is_yours) r.batches)

let two_threads ?(first = true) ?can_change commit =
  let on id at =
    thread ~id ?can_change ~path:"sea.txt" ~line:1
      [ comment 11 at ~review:"R1" ~hunk:sea_hunk ~commit ~body:id ]
  in
  github commit
    ~reviews:[ review "R1" "2026-01-02T00:00:00Z" ~commit ]
    ~threads:
      ((if first then [ on "T1" "2026-01-02T00:00:00Z" ] else [])
      @ [ on "T2" "2026-01-03T00:00:00Z" ])

let a_thread_keeps_its_number () =
  with_pull_request @@ fun dir upstream ->
  let commit = head upstream in
  let r = check_out_json dir (two_threads commit) in
  update dir r (two_threads ~first:false commit);
  Alcotest.(check (list (pair int string)))
    "after the first is deleted"
    [ (2, "T2") ]
    ((show dir r).threads
    |> List.map @@ fun (t : Types.thread) ->
       (Thread_no.to_int t.n, (List.hd t.comments).body))

let moves_threads_as_github_allows () =
  with_pull_request @@ fun dir upstream ->
  let commit = head upstream in
  let r = check_out_json dir (two_threads commit) in
  let resolve (state : Thread_state.t) =
    as_ "you" dir @@ fun session ->
    ignore (Drafts.set_state session r.id (Thread_no.of_int 1) state ~body:None)
  in
  resolve `Resolved;
  Alcotest.check string "never addressed" "invalid_thread_transition"
    (error_kind (fun () -> resolve `Addressed));
  update dir r (two_threads ~can_change:false commit);
  Alcotest.check string "not allowed there" "invalid_thread_transition"
    (error_kind (fun () -> resolve `Resolved));
  Alcotest.check int "nor offered" 0
    (List.length (List.hd (show dir r).threads).valid_transitions)

(* What a submit leaves when it stops before it knows whether GitHub published
   review R9, with its texts. *)
let left_by_a_submit dir ?(verdict = "comment") texts =
  let entries =
    texts
    |> List.map (fun (entry, text) ->
        Format.asprintf
          "INSERT INTO forge_draft_entries VALUES (1, 'you', %d, '%s');" entry
          text)
    |> String.concat " "
  in
  sh dir
    (Format.asprintf
       {|sqlite3 .git/git-nit.db "INSERT INTO forge_drafts VALUES (1, 'you', 'R9', '%s', NULL, NULL); %s"|}
       verdict entries)

let with_r9 commit =
  github commit
    ~reviews:
      [
        review "R1" "2026-01-02T00:00:00Z" ~commit;
        review "R9" "2026-01-04T00:00:00Z" ~commit;
      ]

let clears_a_draft_that_was_published () =
  with_pull_request @@ fun dir upstream ->
  let commit = head upstream in
  let r = check_out_json dir (two_threads commit) in
  as_ "you" dir (fun session ->
      ignore (Drafts.comment session r.id (new_thread 1 1));
      ignore
        (Drafts.set_state session r.id (Thread_no.of_int 1) `Resolved
           ~body:(Some "Done.")));
  left_by_a_submit dir [ (1, "why?"); (2, "Done.") ];
  update dir r (with_r9 commit);
  as_ "you" dir @@ fun session ->
  match (Drafts.show session r.id).entries with
  | [ { action = `Set_state { state = `Resolved; body = None; _ }; _ } ] -> ()
  | entries ->
      Alcotest.failf "expected the state change alone, got %d entries"
        (List.length entries)

let keeps_an_entry_edited_since_it_was_sent () =
  with_pull_request @@ fun dir upstream ->
  let r = check_out dir upstream in
  as_ "you" dir (fun session ->
      let e = Drafts.comment session r.id (new_thread 1 1) in
      ignore (Drafts.comment session r.id (new_thread 1 1));
      ignore (Drafts.edit session r.id e.id ~body:"how?"));
  left_by_a_submit dir [ (1, "why?"); (2, "why?") ];
  update dir r (with_r9 (head upstream));
  as_ "you" dir @@ fun session ->
  match (Drafts.show session r.id).entries with
  | [ { action = `Start_thread { body; _ }; _ } ] ->
      Alcotest.check string "the edited one" "how?" body
  | entries -> Alcotest.failf "expected one, got %d" (List.length entries)

let a_submit_that_worked_is_not_repeated () =
  with_pull_request @@ fun dir upstream ->
  let r = check_out dir upstream in
  as_ "you" dir (fun session ->
      ignore (Drafts.comment session r.id (new_thread 1 1)));
  left_by_a_submit dir ~verdict:"approve" [ (1, "why?") ];
  update dir r (with_r9 (head upstream));
  Alcotest.check string "error" "published_already"
    (error_kind (fun () ->
         as_ "you" dir @@ fun session ->
         Drafts.submit session r.id `Approve ~body:None))

let submits_one_at_a_time () =
  with_pull_request @@ fun dir upstream ->
  let r = check_out dir upstream in
  as_ "you" dir @@ fun session ->
  ignore (Drafts.comment session r.id (new_thread 1 1));
  ignore
  @@ Fs.with_lock
       (Path.of_string (Filename.concat dir ".git/git-nit-submit.lock"))
  @@ fun () ->
  Alcotest.check string "error" "submit_under_way"
    (error_kind (fun () -> Drafts.submit session r.id `Comment ~body:None))

let names_a_drafted_entry_whose_lines_are_gone () =
  with_pull_request @@ fun dir upstream ->
  let r = check_out dir upstream in
  as_ "you" dir (fun session ->
      ignore (Drafts.comment session r.id (new_thread 1 1)));
  sh upstream
    "git rm -q sea.txt && echo lake > lake.txt && git add . && git commit -q \
     -m lake && git push -q origin HEAD:refs/pull/7/head";
  update dir r (github (head upstream));
  Alcotest.check string "error" "drafted_lines_gone"
    (error_kind (fun () ->
         as_ "you" dir @@ fun session ->
         Drafts.submit session r.id `Comment ~body:None))

let reads_a_threads_commit_once_it_can_be_fetched () =
  with_pull_request @@ fun dir upstream ->
  let r = check_out dir upstream in
  let commit = head upstream in
  sh upstream "git commit -q --amend -m between";
  let between = head upstream in
  sh upstream "git push -q origin HEAD:refs/heads/between";
  let json =
    github commit
      ~reviews:[ review "R1" "2026-01-02T00:00:00Z" ~commit:between ]
      ~threads:
        [
          thread ~path:"sea.txt" ~line:1
            [
              comment 11 "2026-01-02T00:00:00Z" ~review:"R1" ~hunk:sea_hunk
                ~commit:between;
            ];
        ]
  in
  Alcotest.check string "error" "git_failed"
    (error_kind (fun () -> unreachable dir @@ fun () -> update dir r json));
  update dir r json;
  match (List.hd (show dir r).threads).anchor with
  | `Current _ -> ()
  | `Modified _ | `Outdated -> Alcotest.fail "expected it current"

(* One read before the state of its pull request was kept beside it. *)
let a_merged_one_stays_open_after_an_upgrade () =
  with_pull_request @@ fun dir upstream ->
  let merged =
    github (head upstream) ~state:"MERGED"
      ~base_oid:(git_out upstream [ "rev-parse"; "main" ])
  in
  let r = check_out_json dir merged in
  Patchset_migration_tests.(
    with_db (Path.of_string (Filename.concat dir ".git/git-nit.db"))
    @@ fun db -> migrate db 7);
  update dir r merged;
  Alcotest.check string "state" "open" (review_state (show dir r))

let says_what_gh_said () =
  with_repo @@ fun dir ->
  (* Without a remote, [gh] fails before it needs a login or a network. *)
  Alcotest.check string "error" "forge_command_failed"
    (error_kind (fun () ->
         as_ "you" dir @@ fun session -> Pull_requests.open_ session `Github 7))

let shows_a_thread_on_several_lines () =
  with_pull_request @@ fun dir upstream ->
  sh upstream
    "printf 'a\n\
     b\n\
     c\n\
     ' > sea.txt && git commit -q -am abc && git push -q origin \
     HEAD:refs/pull/7/head";
  let commit = head upstream in
  let r =
    github commit
      ~reviews:[ review "R1" "2026-01-02T00:00:00Z" ~commit ]
      ~threads:
        [
          thread ~path:"sea.txt" ~line:3 ~start:(`Int 2)
            [
              comment 11 "2026-01-02T00:00:00Z" ~review:"R1"
                ~hunk:"@@ -0,0 +1,3 @@\n+a\n+b\n+c" ~commit;
            ];
        ]
    |> check_out_json dir |> show dir
  in
  let t = List.hd r.threads in
  Alcotest.check string "quoted" "b\nc" t.quoted;
  Alcotest.(check (pair int int))
    "lines" (2, 3)
    (Line.to_one_based t.line_start, Line.to_one_based t.line_end)

let follows_a_renamed_file_on_the_old_side () =
  with_pull_request @@ fun dir upstream ->
  sh upstream
    "git mv a.txt z.txt && git commit -q -m rename && git push -q origin \
     HEAD:refs/pull/7/head";
  let commit = head upstream in
  let r =
    with_thread_on ~side:"LEFT" ~path:"z.txt" ~line:2
      ~hunk:"@@ -1,3 +1,3 @@\n one\n two" commit commit
    |> check_out_json dir |> show dir
  in
  match (List.hd r.threads).anchor with
  | `Current l -> Alcotest.check string "path" "a.txt" (Path.to_string l.path)
  | `Modified _ | `Outdated -> Alcotest.fail "expected it current"

let syncs_more_often_while_viewed () =
  let due ?viewed ?synced () = Auto_sync.is_due ~now:100. ~viewed ~synced in
  let check name expected actual = Alcotest.(check bool) name expected actual in
  check "never synced" true (due ());
  check "synced 20 s ago" false (due ~synced:80. ());
  check "synced 20 s ago, viewed" true (due ~synced:80. ~viewed:99. ());
  check "synced 10 s ago, viewed" false (due ~synced:90. ~viewed:99. ());
  check "synced 20 s ago, viewed long ago" false
    (due ~synced:80. ~viewed:50. ());
  check "synced a minute ago" true (due ~synced:40. ())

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
    case "a comment alone needs a review" a_comment_alone_needs_a_review;
    case "keeps changes made in its worktree" keeps_changes_made_in_its_worktree;
    case "keeps commits made on its branch" keeps_commits_made_on_its_branch;
    case "needs its repository's remote" needs_its_repositorys_remote;
    case "takes a base with no local branch" takes_a_base_with_no_local_branch;
    case "shows a thread" shows_a_thread;
    case "follows a thread from an unseen commit"
      follows_a_thread_from_an_unseen_commit;
    case "follows a thread on the old side" follows_a_thread_on_the_old_side;
    case "a thread on a lost commit is outdated"
      a_thread_on_a_lost_commit_is_outdated;
    case "leaves out what is pending" leaves_out_what_is_pending;
    case "shows comments that are on no lines"
      shows_comments_that_are_on_no_lines;
    case "takes its state from the verdicts" takes_its_state_from_the_verdicts;
    case "closes when the pull request does" closes_when_the_pull_request_does;
    case "one merged already stays open to read"
      one_merged_already_stays_open_to_read;
    case "commits pushed just before a merge keep their diff"
      commits_pushed_just_before_a_merge_keep_their_diff;
    case "a copy in another format is read again"
      a_copy_in_another_format_is_read_again;
    case "an update with nothing new is no event"
      an_update_with_nothing_new_is_no_event;
    case "an update brings new commits" an_update_brings_new_commits;
    case "an update reads threads despite local changes"
      an_update_reads_threads_despite_local_changes;
    case "a review closed here stays closed" a_review_closed_here_stays_closed;
    case "closes without a closing event" closes_without_a_closing_event;
    case "closes though the copy was in another format"
      closes_though_the_copy_was_in_another_format;
    case "keeps an untracked file" (keeps_an_untracked_file "notes.txt");
    case "keeps an ignored file" (keeps_an_untracked_file "ignored.txt");
    case "updates beside another branch in its worktree"
      updates_beside_another_branch_in_its_worktree;
    case "follows a change of base" follows_a_change_of_base;
    case "follows a change of base once it can be fetched"
      follows_a_change_of_base_once_it_can_be_fetched;
    case "reads a thread's commit once it can be fetched"
      reads_a_threads_commit_once_it_can_be_fetched;
    case "a merged one stays open after an upgrade"
      a_merged_one_stays_open_after_an_upgrade;
    case "opens a closed one whose base is gone"
      opens_a_closed_one_whose_base_is_gone;
    case "places a thread across sides on its last line"
      places_a_thread_across_sides_on_its_last_line;
    case "only a person can write" only_a_person_can_write;
    case "nobody approves their own" nobody_approves_their_own;
    case "comments only on what the diff shows"
      comments_only_on_what_the_diff_shows;
    case "knows your own reviews" knows_your_own_reviews;
    case "a thread keeps its number" a_thread_keeps_its_number;
    case "moves threads as GitHub allows" moves_threads_as_github_allows;
    case "clears a draft that was published" clears_a_draft_that_was_published;
    case "keeps an entry edited since it was sent"
      keeps_an_entry_edited_since_it_was_sent;
    case "a submit that worked is not repeated"
      a_submit_that_worked_is_not_repeated;
    case "submits one at a time" submits_one_at_a_time;
    case "names a drafted entry whose lines are gone"
      names_a_drafted_entry_whose_lines_are_gone;
    case "says what gh said" says_what_gh_said;
    case "shows a thread on several lines" shows_a_thread_on_several_lines;
    case "follows a renamed file on the old side"
      follows_a_renamed_file_on_the_old_side;
    case "syncs more often while viewed" syncs_more_often_while_viewed;
    case "matches remotes to repositories" matches_remotes_to_repositories;
  ]
