(* Reviews real pull requests on GitHub, as whoever [gh] is logged in as. Each
   test opens a pull request of its own and closes it. Run them with
   [dune build @e2e]; [dune test] leaves them out. *)

open Model
open Review
open Types

let repository =
  Sys.getenv_opt "GIT_NIT_E2E_REPOSITORY"
  |> Option.value ~default:"andyyu2004/git-nit-scratch"

let run ?(dir = ".") command =
  let ic =
    Unix.open_process_in
      (Format.asprintf "cd %s && (%s)" (Filename.quote dir) command)
  in
  let out = In_channel.input_all ic in
  match Unix.close_process_in ic with
  | WEXITED 0 -> String.trim out
  | WEXITED _ | WSIGNALED _ | WSTOPPED _ ->
      Alcotest.failf "failed: %s\n%s" command out

let sh dir command = ignore (run ~dir command : string)

type fixture = { dir : string; number : int; branch : string }

let clone dir =
  sh "."
    (Format.asprintf
       "git init -q -b main %s && cd %s && git config \
        credential.https://github.com.helper '' && git config --add \
        credential.https://github.com.helper '!gh auth git-credential' && git \
        config user.name t && git config user.email t@t && git config \
        commit.gpgsign false && git remote add origin https://github.com/%s && \
        git fetch -q origin main && git reset -q --hard origin/main && git \
        branch -q -u origin/main"
       (Filename.quote dir) (Filename.quote dir) repository)

(* A pull request that [change] makes to numbers.txt, which has the numbers
   from one to twelve, a line each. *)
let with_pull_request name change f =
  let dir = Filename.temp_dir "git-nit-e2e" "" in
  let branch =
    Format.asprintf "e2e-%s-%d-%.0f" name (Unix.getpid ()) (Unix.time ())
  in
  Fun.protect ~finally:(fun () ->
      sh "." (Format.asprintf "rm -rf %s %s-worktrees" dir dir))
  @@ fun () ->
  clone dir;
  sh dir
    (Format.asprintf
       "git checkout -q -b %s && %s && git add -A && git commit -q -m %s && \
        git push -q origin %s 2>&1"
       branch change name branch);
  Fun.protect ~finally:(fun () ->
      sh dir (Format.asprintf "git push -q origin --delete %s 2>&1" branch))
  @@ fun () ->
  let url =
    run ~dir
      (Format.asprintf
         "gh pr create -R %s --base main --head %s --title %s --body 'A test.' \
          2>/dev/null"
         repository branch name)
  in
  let number = Filename.basename url |> int_of_string in
  Fun.protect ~finally:(fun () ->
      sh dir
        (Format.asprintf "gh pr close %d -R %s >/dev/null 2>&1" number
           repository))
  @@ fun () -> f { dir; number; branch }

let with_session { dir; _ } f =
  Eio_main.run @@ fun stdenv ->
  Session.with_open stdenv ~dir:(Path.of_string dir)
    ~actor:(Named { name = Author.of_string "tester"; kind = `Person })
    f

let open_review f =
  with_session f @@ fun session ->
  (Pull_requests.open_ session `Github f.number).id

let show f rid = with_session f @@ fun session -> Reviews.show session rid

let entries f rid =
  with_session f @@ fun session -> List.length (Drafts.show session rid).entries

let line n = Option.get (Line.of_one_based n)

let thread ?(path = "numbers.txt") ?(side = `New) ?suggestion first last body :
    New_thread.t =
  {
    path = Path.of_string path;
    side;
    lines = { first = line first; last = line last };
    body;
    suggestion;
  }

let comment f rid t =
  with_session f @@ fun session -> ignore (Drafts.comment session rid t)

let submit ?body f rid =
  with_session f @@ fun session -> Drafts.submit session rid `Comment ~body

(* What GitHub says, not through git-nit: [jq]'s output on a REST path of the
   pull request. *)
let github f path jq =
  run
    (Format.asprintf "gh api repos/%s/pulls/%d%s --jq %s" repository f.number
       path (Filename.quote jq))

let string = Alcotest.string
let int = Alcotest.int

let error_kind f =
  match f () with
  | _ -> Alcotest.fail "expected an error"
  | exception Error.Error e -> Error.kind e

let change_two = "sed -i.bak s/^two$/TWO/ numbers.txt && rm numbers.txt.bak"

let publishes_one_review () =
  with_pull_request "publishes" change_two @@ fun f ->
  let rid = open_review f in
  comment f rid (thread 1 2 "On two lines." ~suggestion:"one and two");
  comment f rid (thread ~side:`Old 2 2 "On the old side.");
  (* The last line of the diff's context. *)
  comment f rid (thread 5 5 "At the end.");
  let submitted = submit f rid ~body:"A note." in
  Alcotest.check string "comments"
    {|1-2 RIGHT On two lines.

```suggestion
one and two
```
null-2 LEFT On the old side.
null-5 RIGHT At the end.|}
    (github f "/comments"
       {|sort_by(.id)[] | "\(.start_line)-\(.line) \(.side) \(.body)"|});
  Alcotest.check string "reviews" "COMMENTED A note."
    (github f "/reviews" {|.[] | "\(.state) \(.body)"|});
  Alcotest.(check bool)
    "the batch, as ours" true (Option.get submitted.batch).is_yours;
  Alcotest.check int "threads read back" 3 (List.length (show f rid).threads);
  Alcotest.check int "left in the draft" 0 (entries f rid)

let state f rid = (List.hd (show f rid).threads).state |> Thread_state.to_string

let move f rid state ~body =
  with_session f @@ fun session ->
  ignore (Drafts.set_state session rid (Thread_no.of_int 1) state ~body)

let replies_and_resolves () =
  with_pull_request "replies" change_two @@ fun f ->
  let rid = open_review f in
  comment f rid (thread 2 2 "Why?");
  ignore (submit f rid);
  with_session f (fun session ->
      ignore
        (Drafts.reply session rid (Thread_no.of_int 1) ~body:"Because."
           ~suggestion:None));
  move f rid `Resolved ~body:(Some "Fine.");
  ignore (submit f rid);
  Alcotest.check string "resolved" "resolved" (state f rid);
  Alcotest.check string "comments" "Why? Because. Fine."
    (github f "/comments" {|sort_by(.id) | map(.body) | join(" ")|});
  Alcotest.check string "replies share a review" "2"
    (github f "/reviews" "length");
  move f rid `Open ~body:None;
  let submitted = submit f rid in
  Alcotest.check string "reopened" "open" (state f rid);
  Alcotest.(check bool)
    "a state change alone is no review" true
    (Option.is_none submitted.batch)

let comments_on_a_renamed_file () =
  with_pull_request "renames" (change_two ^ " && git mv numbers.txt n.txt")
  @@ fun f ->
  let rid = open_review f in
  comment f rid (thread ~side:`Old 2 2 "Before the rename.");
  ignore (submit f rid);
  Alcotest.check string "path on GitHub" "n.txt"
    (github f "/comments" ".[].path");
  match (List.hd (show f rid).threads).anchor with
  | `Current l ->
      Alcotest.check string "path here" "numbers.txt" (Path.to_string l.path)
  | `Modified _ | `Outdated -> Alcotest.fail "expected it current"

let follows_a_force_push () =
  with_pull_request "pushes" change_two @@ fun f ->
  let rid = open_review f in
  comment f rid (thread 2 2 "Why?");
  ignore (submit f rid);
  sh f.dir
    (Format.asprintf
       "(echo zero; cat numbers.txt) > n && mv n numbers.txt && git commit -q \
        -a --amend -m again && git push -q -f origin %s 2>&1"
       f.branch);
  (* GitHub takes a moment to move the pull request's head. *)
  let rec sync tries =
    with_session f (fun session -> Pull_requests.sync session rid);
    if List.length (show f rid).patchsets < 2 then
      if tries = 0 then Alcotest.fail "the push never arrived"
      else begin
        Unix.sleep 2;
        sync (tries - 1)
      end
  in
  sync 10;
  match (List.hd (show f rid).threads).anchor with
  | `Current l -> Alcotest.check int "line" 3 (Line.to_one_based l.line_start)
  | `Modified _ | `Outdated -> Alcotest.fail "expected it current"

let comments_on_the_whole () =
  with_pull_request "whole" change_two @@ fun f ->
  let rid = open_review f in
  comment f rid (thread 2 2 "Why?");
  let { comment = published } : commented =
    with_session f @@ fun session ->
    Review_comments.publish session rid ~body:"Nice."
  in
  Alcotest.check string "read back" "Nice." (Option.get published).body;
  Alcotest.check string "on GitHub" "Nice."
    (run
       (Format.asprintf "gh api repos/%s/issues/%d/comments --jq '.[].body'"
          repository f.number));
  Alcotest.check int "no review" 0 (List.length (show f rid).batches);
  Alcotest.check int "still in the draft" 1 (entries f rid)

(* Start a review on GitHub, with a comment, without submitting it; its id. *)
let start_pending f comment =
  let pull_request = github f "" ".node_id" in
  run
    (Format.asprintf
       {|gh api graphql -f query='mutation($id: ID!, $body: String!) { addPullRequestReview(input: {pullRequestId: $id, threads: [{path: "numbers.txt", line: 2, side: RIGHT, body: $body}]}) { pullRequestReview { id } } }' -f id=%s -f body=%s --jq .data.addPullRequestReview.pullRequestReview.id|}
       pull_request (Filename.quote comment))

let count_pending f =
  github f "/reviews" {|map(select(.state == "PENDING")) | length|}

let leaves_a_pending_review_alone () =
  with_pull_request "pending" change_two @@ fun f ->
  let rid = open_review f in
  comment f rid (thread 2 2 "Why?");
  ignore (start_pending f "Mine." : string);
  Alcotest.check string "error" "forge_draft_exists"
    (error_kind (fun () -> submit f rid));
  Alcotest.check string "still there" "1" (count_pending f);
  Alcotest.check int "ours too" 1 (entries f rid)

(* As when git-nit stopped halfway through a submit. *)
let left_by_a_submit f forge_id text =
  sh f.dir
    (Format.asprintf
       {|sqlite3 .git/git-nit.db "INSERT INTO forge_drafts VALUES (1, 'tester', '%s', 'comment', NULL, NULL); INSERT INTO forge_draft_entries VALUES (1, 'tester', (SELECT max(id) FROM draft_entries), '%s')"|}
       forge_id text)

let a_submit_cut_off_can_be_repeated () =
  with_pull_request "repeats" change_two @@ fun f ->
  let rid = open_review f in
  comment f rid (thread 2 2 "Why?");
  left_by_a_submit f (start_pending f "Why?") "Why?";
  ignore (submit f rid);
  Alcotest.check string "comments" "1" (github f "/comments" "length");
  Alcotest.check string "pending" "0" (count_pending f)

let keeps_what_was_added_to_ours () =
  with_pull_request "adds" change_two @@ fun f ->
  let rid = open_review f in
  comment f rid (thread 2 2 "Why?");
  left_by_a_submit f (start_pending f "Typed on GitHub.") "Why?";
  Alcotest.check string "error" "forge_draft_exists"
    (error_kind (fun () -> submit f rid));
  Alcotest.check string "still there" "1" (count_pending f)

let a_submit_that_worked_is_not_repeated () =
  with_pull_request "settles" change_two @@ fun f ->
  let rid = open_review f in
  comment f rid (thread 2 2 "Why?");
  ignore (submit f rid);
  comment f rid (thread 2 2 "Why?");
  left_by_a_submit f (github f "/reviews" ".[0].node_id") "Why?";
  Alcotest.check string "error" "published_already"
    (error_kind (fun () -> submit f rid));
  Alcotest.check string "comments" "1" (github f "/comments" "length");
  Alcotest.check int "left in the draft" 0 (entries f rid)

let () =
  let case name f = Alcotest.test_case name `Quick f in
  Alcotest.run "git-nit on GitHub"
    [
      ( "publishing",
        [
          case "publishes one review" publishes_one_review;
          case "replies and resolves" replies_and_resolves;
          case "comments on the whole" comments_on_the_whole;
          case "comments on a renamed file" comments_on_a_renamed_file;
          case "follows a force push" follows_a_force_push;
          case "leaves a pending review alone" leaves_a_pending_review_alone;
          case "a submit cut off can be repeated"
            a_submit_cut_off_can_be_repeated;
          case "keeps what was added to ours" keeps_what_was_added_to_ours;
          case "a submit that worked is not repeated"
            a_submit_that_worked_is_not_repeated;
        ] );
    ]
