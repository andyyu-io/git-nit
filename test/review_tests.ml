open Model
open Review
open Database
open Storage
open Types
open Fixtures

let agent = Author.of_string "agent"
let you = Author.of_string "you"

let as_ actor dir f =
  Eio_main.run @@ fun stdenv ->
  Session.with_open stdenv ~dir:(Path.of_string dir)
    ~actor:(Named { name = actor; kind = `Person })
    f

let request dir =
  as_ agent dir @@ fun session ->
  (Reviews.request session ~title:"Change a" ~body:"" ~base:"main" ()).id

let state_name s = Review_state_kind.to_string (Review_state.kind s)
let verdict_name = Latest_verdict.to_string

let new_thread ?(side = `New) ?(path = "a.txt") ?(body = "why?") range :
    New_thread.t =
  { path = Path.of_string path; side; lines = range; body; suggestion = None }

let expect_error kind f =
  match f () with
  | _ -> Alcotest.failf "expected the error %s" kind
  | exception Error.Error e ->
      Alcotest.(check string) "error kind" kind (Error.kind e)

let kind : watch_event -> string = function
  | `Snapshot _ -> "snapshot"
  | `Comment _ -> "comment"
  | `Addressed _ -> "addressed"
  | `Resolved _ -> "resolved"
  | `Reopened _ -> "reopened"
  | `Review_comment _ -> "review_comment"
  | `Approved _ -> "approved"
  | `Changes_requested _ -> "changes_requested"
  | `Closed _ -> "closed"

let kinds = List.map kind

let anchor_name : anchor -> string = function
  | `Current _ -> "current"
  | `Modified _ -> "modified"
  | `Outdated -> "outdated"

let int = Alcotest.int
let string = Alcotest.string
let strings = Alcotest.(list string)
let carol = Author.of_string "carol"

let started (e : draft_entry) =
  match e.action with
  | `Start_thread s -> s
  | `Reply _ | `Set_state _ -> Alcotest.fail "expected a new thread"

let submit ?verdict who dir rid =
  as_ who dir (fun session -> Drafts.submit session rid verdict ~body:None)

(* A review with one published thread, started by [you] on line 2. *)
let with_thread f =
  with_repo @@ fun dir ->
  let rid = request dir in
  as_ you dir (fun session ->
      ignore (Drafts.comment session rid (new_thread (lines 2 2))));
  ignore (submit you dir rid);
  f dir rid (Thread_no.of_int 1)

let state_of who dir rid tn =
  as_ who dir @@ fun session ->
  match
    List.find_opt
      (fun (t : thread) -> Thread_no.equal t.n tn)
      (Reviews.threads session rid None)
  with
  | Some t -> Thread_state.to_string t.state
  | None -> Alcotest.fail "thread missing"

let conflicts (s : submitted) =
  List.map
    (fun (c : conflicting_change) ->
      Format.asprintf "%a/%a/%a" Thread_state.pp c.wanted Thread_state.pp
        c.found Author.pp c.conflicted_with.name)
    s.conflicts

(* Reviews *)

let request_records_the_first_snapshot () =
  with_repo @@ fun dir ->
  let rid = request dir in
  as_ you dir @@ fun session ->
  let d = Reviews.show session rid in
  Alcotest.check int "snapshots" 1 (List.length d.snapshots);
  Alcotest.check string "state" "open" (state_name d.state);
  Alcotest.check string "branch" "feature" d.branch

let the_list_counts_threads_by_state () =
  with_thread @@ fun dir rid tn ->
  as_ you dir (fun session ->
      ignore (Drafts.comment session rid (new_thread (lines 1 1)));
      ignore (Drafts.comment session rid (new_thread (lines 3 3)));
      ignore (Drafts.comment session rid (new_thread (lines 4 4))));
  ignore (submit you dir rid);
  as_ you dir (fun session ->
      ignore
        (Drafts.set_state session rid (Thread_no.of_int 2) `Resolved ~body:None));
  ignore (submit you dir rid);
  as_ agent dir (fun session ->
      ignore (Drafts.set_state session rid tn `Addressed ~body:None));
  ignore (submit agent dir rid);
  let counts =
    List.map
      (fun (r : review_summary) -> (r.open_threads, r.addressed_threads))
      (as_ you dir (fun session -> (Reviews.list session ()).reviews))
  in
  Alcotest.(check (list (pair int int))) "open and addressed" [ (2, 1) ] counts

let a_batch_keeps_the_snapshot_it_was_submitted_on () =
  with_repo @@ fun dir ->
  let rid = request dir in
  as_ you dir (fun session ->
      ignore (Drafts.comment session rid (new_thread (lines 2 2))));
  ignore (submit you dir rid);
  sh dir "printf 'one\n' > a.txt && git commit -q -am more";
  as_ you dir (fun session ->
      ignore
        (Drafts.reply session rid (Thread_no.of_int 1) ~body:"and?"
           ~suggestion:None));
  ignore (submit you dir rid);
  as_ you dir @@ fun session ->
  let d = Reviews.show session rid in
  Alcotest.(check (list int))
    "batch snapshots" [ 1; 2 ]
    (List.map (fun (b : batch) -> Snapshot_no.to_int b.snapshot) d.batches)

let bases dir rid =
  as_ you dir @@ fun session ->
  List.map
    (fun (r : snapshot) -> Oid.to_string r.base)
    (Reviews.show session rid).snapshots

let a_stale_base_uses_its_upstream () =
  with_stale_main @@ fun dir ->
  let rid = request dir in
  sh dir "git commit -q --allow-empty -m more";
  let upstream = git_out dir [ "rev-parse"; "origin/main" ] in
  Alcotest.check strings "bases" [ upstream; upstream ] (bases dir rid)

let unpushed_base_commits_are_not_reviewed () =
  with_repo @@ fun dir ->
  push_main dir;
  sh dir
    "git checkout -q main && git commit -q --allow-empty -m unpushed && git \
     checkout -q feature && git rebase -q main";
  let rid = request dir in
  Alcotest.check strings "bases"
    [ git_out dir [ "rev-parse"; "main" ] ]
    (bases dir rid)

let a_missing_upstream_is_ignored () =
  with_stale_main @@ fun dir ->
  sh dir "git update-ref -d refs/remotes/origin/main";
  let rid = request dir in
  Alcotest.check strings "bases"
    [ git_out dir [ "rev-parse"; "main" ] ]
    (bases dir rid)

let a_rebase_records_the_moved_base () =
  with_repo @@ fun dir ->
  let rid = request dir in
  sh dir
    "git checkout -q main && printf 'sea\n\
     ' > c.txt && git add c.txt && git commit -q -m c && git checkout -q \
     feature && git rebase -q main";
  let main = git_out dir [ "rev-parse"; "main" ] in
  let feature = git_out dir [ "rev-parse"; "feature" ] in
  as_ you dir @@ fun session ->
  let d = Reviews.show session rid in
  let oids (v : snapshot) =
    Format.asprintf "%a %a" Oid.pp v.base Oid.pp v.head
  in
  match d.snapshots with
  | [ first; second ] ->
      Alcotest.(check bool)
        "first base is not main" false
        (String.equal (Format.asprintf "%a" Oid.pp first.base) main);
      Alcotest.check string "second"
        (Format.asprintf "%s %s" main feature)
        (oids second)
  | vs -> Alcotest.failf "expected 2 snapshots, got %d" (List.length vs)

(* A review of [child], whose base is [feature]. *)
let request_stacked dir =
  sh dir "git checkout -q -b child && git commit -q --allow-empty -m child";
  as_ agent dir @@ fun session ->
  (Reviews.request session ~title:"t" ~body:"" ~base:"feature" ()).id

let a_review_whose_base_is_gone_moves_to_main () =
  with_repo @@ fun dir ->
  let rid = request_stacked dir in
  sh dir "git branch -D feature && git commit -q --allow-empty -m more";
  as_ you dir @@ fun session ->
  let bases =
    (Reviews.list session ()).reviews
    |> List.map (fun (r : review_summary) -> r.base)
  in
  Alcotest.check strings "bases listed" [ "main" ] bases;
  let shown = Reviews.show session rid in
  Alcotest.check string "base" "main" shown.base;
  Alcotest.check strings "snapshots' bases"
    [
      git_out dir [ "rev-parse"; "child~2" ];
      git_out dir [ "rev-parse"; "main" ];
    ]
    (List.map (fun (p : snapshot) -> Oid.to_string p.base) shown.snapshots)

(* The review can still be listed, shown and closed, at its first snapshot. *)
let check_stays_at_its_first_snapshot dir rid =
  as_ you dir @@ fun session ->
  let listed =
    (Reviews.list session ()).reviews
    |> List.map (fun (r : review_summary) -> r.id)
  in
  Alcotest.(check bool) "listed" true (List.mem rid listed);
  let shown = Reviews.show session rid in
  Alcotest.check int "snapshots" 1 (List.length shown.snapshots);
  let closed = Reviews.close session rid `Cancelled in
  Alcotest.check string "state" "cancelled" (state_name closed.state)

let a_review_with_no_base_or_main_stays_as_it_was () =
  with_repo @@ fun dir ->
  let rid = request_stacked dir in
  sh dir "git branch -D feature main && git commit -q --allow-empty -m more";
  check_stays_at_its_first_snapshot dir rid

let a_branch_without_shared_history_records_no_snapshot () =
  with_repo @@ fun dir ->
  let rid = request dir in
  sh dir
    "git checkout -q --orphan fresh && git commit -q -m fresh && git branch -f \
     feature fresh";
  check_stays_at_its_first_snapshot dir rid

let a_review_whose_base_is_gone_moves_before_a_push () =
  with_repo @@ fun dir ->
  let rid = request_stacked dir in
  sh dir "git branch -D feature";
  as_ you dir @@ fun session ->
  let shown = Reviews.show session rid in
  Alcotest.check string "base" "main" shown.base;
  Alcotest.check strings "snapshots' base branches" [ "feature"; "main" ]
    (List.map (fun (p : snapshot) -> p.base_branch) shown.snapshots)

let changing_the_base_records_a_snapshot () =
  with_repo @@ fun dir ->
  let rid = request_stacked dir in
  let edited =
    as_ agent dir @@ fun session -> Reviews.edit session ~base:"main" rid
  in
  Alcotest.check string "base" "main" edited.base;
  match edited.snapshots with
  | [ first; second ] ->
      Alcotest.check strings "base branches" [ "feature"; "main" ]
        [ first.base_branch; second.base_branch ];
      Alcotest.check string "the same head" (Oid.to_string first.head)
        (Oid.to_string second.head);
      Alcotest.check string "forked from main"
        (git_out dir [ "rev-parse"; "main" ])
        (Oid.to_string second.base)
  | vs -> Alcotest.failf "expected 2 snapshots, got %d" (List.length vs)

let the_same_base_records_nothing () =
  with_repo @@ fun dir ->
  let rid = request_stacked dir in
  let edited =
    as_ agent dir @@ fun session -> Reviews.edit session ~base:"feature" rid
  in
  Alcotest.check int "snapshots" 1 (List.length edited.snapshots)

let a_base_must_be_another_branch_with_shared_history () =
  with_repo @@ fun dir ->
  let rid = request dir in
  sh dir
    "git checkout -q --orphan fresh && git commit -q -m fresh && git \
     checkout      -q feature";
  as_ agent dir @@ fun session ->
  let edit base () = Reviews.edit session ~base rid in
  expect_error "base_is_branch" (edit "feature");
  expect_error "branch_not_found" (edit "nowhere");
  expect_error "no_merge_base" (edit "fresh");
  Alcotest.check string "unchanged" "main" (Reviews.show session rid).base

let only_the_author_changes_the_base_of_an_open_review () =
  with_repo @@ fun dir ->
  let rid = request_stacked dir in
  as_ you dir (fun session ->
      expect_error "author_only" (fun () ->
          Reviews.edit session ~base:"main" rid));
  as_ agent dir @@ fun session ->
  ignore (Reviews.close session rid `Cancelled : review);
  expect_error "review_closed" (fun () -> Reviews.edit session ~base:"main" rid)

let a_review_of_its_base_fails () =
  with_repo @@ fun dir ->
  as_ agent dir @@ fun session ->
  expect_error "base_is_branch" @@ fun () ->
  Reviews.request session ~title:"t" ~body:"" ~base:"feature" ()

let request_twice_on_a_branch_fails () =
  with_repo @@ fun dir ->
  ignore (request dir);
  expect_error "open_review_exists" (fun () -> request dir)

let request_on_a_detached_head_fails () =
  with_repo @@ fun dir ->
  sh dir "git checkout -q --detach";
  expect_error "detached_head" (fun () -> request dir)

let request_with_a_missing_base_fails () =
  with_repo @@ fun dir ->
  expect_error "branch_not_found" @@ fun () ->
  as_ agent dir @@ fun session ->
  Reviews.request session ~title:"t" ~body:"" ~base:"trunk" ()

let request_of_another_branch () =
  with_repo @@ fun dir ->
  let feature = git_out dir [ "rev-parse"; "feature" ] in
  sh dir "git checkout -q main";
  let r =
    as_ agent dir @@ fun session ->
    Reviews.request session ~head:"feature" ~title:"t" ~body:"" ~base:"main" ()
  in
  Alcotest.(check string) "branch" "feature" r.branch;
  Alcotest.(check string)
    "head" feature
    (Format.asprintf "%a" Oid.pp (List.hd r.snapshots).head)

let request_of_another_branch_on_a_detached_head () =
  with_repo @@ fun dir ->
  sh dir "git checkout -q --detach";
  let r =
    as_ agent dir @@ fun session ->
    Reviews.request session ~head:"feature" ~title:"t" ~body:"" ~base:"main" ()
  in
  Alcotest.(check string) "branch" "feature" r.branch

let request_of_a_missing_branch_fails () =
  with_repo @@ fun dir ->
  expect_error "branch_not_found" @@ fun () ->
  as_ agent dir @@ fun session ->
  Reviews.request session ~head:"nope" ~title:"t" ~body:"" ~base:"main" ()

let unknown_review_fails () =
  with_repo @@ fun dir ->
  expect_error "review_not_found" @@ fun () ->
  as_ you dir (fun session -> Reviews.show session (Review_id.of_int 42))

(* Drafts *)

let drafts_are_hidden_until_submitted () =
  with_repo @@ fun dir ->
  let rid = request dir in
  let e =
    as_ you dir @@ fun session ->
    Drafts.comment session rid (new_thread (lines 2 2))
  in
  Alcotest.check string "quoted" "two changed" (started e).quoted;
  as_ you dir (fun session ->
      Alcotest.check int "no threads yet, even for you" 0
        (List.length (Reviews.threads session rid None));
      Alcotest.check int "your draft" 1
        (List.length (Drafts.show session rid).entries));
  as_ agent dir (fun session ->
      Alcotest.check int "agent sees no threads" 0
        (List.length (Reviews.threads session rid None));
      Alcotest.check int "agent's draft" 0
        (List.length (Drafts.show session rid).entries));
  ignore (submit you dir rid);
  as_ you dir (fun session ->
      Alcotest.check int "draft emptied" 0
        (List.length (Drafts.show session rid).entries));
  as_ agent dir @@ fun session ->
  let ts = Reviews.threads session rid None in
  Alcotest.check int "agent sees the thread" 1 (List.length ts);
  Alcotest.check int "with its comment" 1 (List.length (List.hd ts).comments);
  Alcotest.check strings "events" [ "comment" ]
    (kinds (Events.pending session rid));
  Alcotest.check strings "events are seen once" []
    (kinds (Events.pending session rid))

let entries_apply_in_order () =
  with_thread @@ fun dir rid tn ->
  as_ agent dir (fun session ->
      ignore (Drafts.reply session rid tn ~body:"first" ~suggestion:None);
      ignore (Drafts.set_state session rid tn `Addressed ~body:(Some "second"));
      ignore (Drafts.comment session rid (new_thread (lines 1 1))));
  let s = submit agent dir rid in
  Alcotest.check strings "no conflicts" [] (conflicts s);
  as_ you dir @@ fun session ->
  match Reviews.threads session rid None with
  | [ t1; t2 ] ->
      Alcotest.check strings "comments"
        [ "why?"; "first"; "second" ]
        (List.map (fun (c : comment) -> c.body) t1.comments);
      Alcotest.check string "state" "addressed"
        (Thread_state.to_string t1.state);
      Alcotest.check int "new thread numbered at submit" 2
        (Thread_no.to_int t2.n)
  | ts -> Alcotest.failf "expected two threads, got %d" (List.length ts)

(* What each batch did, as [thread: new comments -> new state]. *)
let changes (b : batch) =
  List.map
    (fun (c : thread_change) ->
      Format.asprintf "%a: %s -> %s" Thread_no.pp c.thread
        (String.concat ", " (List.map (fun (c : comment) -> c.body) c.comments))
        (Option.fold ~none:"unmoved" ~some:Thread_state.to_string c.state))
    b.threads

let a_batch_says_what_it_did () =
  with_thread @@ fun dir rid tn ->
  as_ you dir (fun session ->
      ignore (Drafts.set_state session rid tn `Resolved ~body:None);
      ignore (Drafts.comment session rid (new_thread ~body:"new" (lines 1 1))));
  ignore (submit you dir rid);
  as_ you dir (fun session ->
      ignore (Drafts.set_state session rid tn `Open ~body:(Some "still broken"));
      ignore (Drafts.reply session rid tn ~body:"see?" ~suggestion:None));
  ignore (submit you dir rid);
  as_ you dir (fun session ->
      ignore (Drafts.set_state session rid tn `Resolved ~body:(Some "oh"));
      ignore (Drafts.set_state session rid tn `Open ~body:None));
  ignore (submit you dir rid);
  as_ agent dir @@ fun session ->
  Alcotest.(check (list strings))
    "changes"
    [
      [ "1: why? -> unmoved" ];
      [ "1:  -> resolved"; "2: new -> unmoved" ];
      [ "1: still broken, see? -> open" ];
      [ "1: oh -> open" ];
    ]
    (List.map changes (Reviews.show session rid).batches)

let watch_prints_each_thing_a_batch_did () =
  with_thread @@ fun dir rid tn ->
  as_ agent dir (fun session ->
      ignore (Events.pending session rid);
      ignore (Drafts.set_state session rid tn `Addressed ~body:None));
  ignore (submit agent dir rid);
  as_ you dir (fun session ->
      Alcotest.check strings "to the reviewer"
        [ "snapshot"; "addressed" ]
        (kinds (Events.pending session rid));
      ignore (Drafts.set_state session rid tn `Open ~body:(Some "still broken"));
      ignore (Drafts.comment session rid (new_thread ~body:"new" (lines 1 1)));
      ignore
        (Drafts.submit session rid (Some `Request_changes)
           ~body:(Some "two left"));
      ignore (Drafts.set_state session rid tn `Resolved ~body:None);
      ignore (Drafts.submit session rid (Some `Approve) ~body:None));
  as_ agent dir @@ fun session ->
  let described (e : watch_event) =
    match e with
    | `Comment e ->
        Format.asprintf "%a comment on %a: %s" Batch_no.pp e.batch Thread_no.pp
          e.thread e.comment.body
    | `Addressed t | `Resolved t | `Reopened t ->
        Format.asprintf "%a %s %a" Batch_no.pp t.batch (kind e) Thread_no.pp
          t.thread
    | `Review_comment n ->
        Format.asprintf "%a on the review: %s"
          (Format.pp_print_option Batch_no.pp)
          n.batch n.body
    | `Approved v | `Changes_requested v ->
        Format.asprintf "%a %s by %a" Batch_no.pp v.batch (kind e) Author.pp
          v.author.name
    | `Snapshot _ | `Closed _ -> kind e
  in
  Alcotest.check strings "to the author"
    [
      "3 comment on 1: still broken";
      "3 reopened 1";
      "3 comment on 2: new";
      "3 on the review: two left";
      "3 changes_requested by you";
      "4 resolved 1";
      "4 approved by you";
    ]
    (List.map described (Events.pending session rid))

let watch_once_waits_for_what_passes_its_filter () =
  with_thread @@ fun dir rid tn ->
  as_ you dir (fun session ->
      ignore (Drafts.set_state session rid tn `Resolved ~body:None));
  ignore (submit you dir rid);
  as_ agent dir @@ fun session ->
  let filter =
    match Event_filter.parse {|.kind != "resolved" and .kind != "comment"|} with
    | Ok filter -> filter
    | Error reason -> Alcotest.fail reason
  in
  let seen = ref [] in
  Eio.Fiber.both
    (fun () ->
      Events.watch ~filter session rid Once (fun e -> seen := e :: !seen))
    (fun () ->
      Eio_unix.sleep 0.2;
      Alcotest.check strings "still waiting" [] (kinds !seen);
      ignore (submit ~verdict:`Approve you dir rid));
  Alcotest.check strings "what passes" [ "approved" ] (kinds !seen);
  Alcotest.check strings "the rest was skipped" []
    (kinds (Events.pending session rid))

let an_event_its_filter_fails_on_isnt_skipped () =
  with_thread @@ fun dir rid _ ->
  as_ agent dir @@ fun session ->
  let filter =
    match Event_filter.parse {|.knd == "comment"|} with
    | Ok filter -> filter
    | Error reason -> Alcotest.fail reason
  in
  expect_error "event_filter_failed" (fun () ->
      Events.watch ~filter session rid Once ignore);
  Alcotest.check strings "still to read" [ "comment" ]
    (kinds (Events.pending session rid))

let watch_skips_a_batch_that_did_nothing () =
  with_thread @@ fun dir rid tn ->
  as_ agent dir (fun session ->
      ignore (Drafts.set_state session rid tn `Addressed ~body:None));
  as_ you dir (fun session ->
      ignore (Drafts.set_state session rid tn `Resolved ~body:None));
  ignore (submit you dir rid);
  as_ carol dir (fun session -> ignore (Events.pending session rid));
  Alcotest.check int "conflicts" 1
    (List.length (submit agent dir rid).conflicts);
  ignore (as_ you dir (fun session -> Reviews.close session rid `Cancelled));
  as_ carol dir @@ fun session ->
  Alcotest.check strings "only the closing" [ "closed" ]
    (kinds (Events.pending session rid))

let own_events_are_not_reported () =
  with_repo @@ fun dir ->
  let rid = request dir in
  as_ you dir (fun session ->
      ignore (Drafts.comment session rid (new_thread (lines 1 1))));
  ignore (submit you dir rid);
  as_ you dir @@ fun session ->
  Alcotest.check strings "events" [ "snapshot" ]
    (kinds (Events.pending session rid))

let nothing_to_submit_fails () =
  with_repo @@ fun dir ->
  let rid = request dir in
  expect_error "nothing_to_submit" (fun () -> submit you dir rid)

let a_body_alone_can_be_submitted () =
  with_repo @@ fun dir ->
  let rid = request dir in
  as_ you dir @@ fun session ->
  let s = Drafts.submit session rid None ~body:(Some "looks reasonable") in
  Alcotest.check int "threads" 0 (List.length s.batch.threads)

let a_review_comment_leaves_the_draft () =
  with_repo @@ fun dir ->
  let rid = request dir in
  as_ you dir (fun session ->
      ignore (Drafts.comment session rid (new_thread (lines 1 1)));
      ignore (Reviews.comment session rid ~body:"looks reasonable");
      Alcotest.check int "still drafted" 1
        (List.length (Drafts.show session rid).entries);
      Alcotest.check int "threads published" 0
        (List.length (Reviews.threads session rid None)));
  as_ agent dir @@ fun session ->
  match Events.pending session rid with
  | [ `Review_comment { batch = None; body; _ } ] ->
      Alcotest.check string "body" "looks reasonable" body
  | events ->
      Alcotest.failf "expected a review comment by itself, got %s"
        (String.concat ", " (kinds events))

let a_review_comment_is_not_a_batch () =
  with_repo @@ fun dir ->
  let rid = request dir in
  as_ you dir @@ fun session ->
  ignore (Reviews.comment session rid ~body:"first");
  ignore (Drafts.submit session rid None ~body:(Some "a review"));
  ignore (Reviews.comment session rid ~body:"second");
  let r = Reviews.show session rid in
  Alcotest.check strings "comments"
    [ "1 first"; "2 a review, batch 1"; "3 second" ]
    (r.comments
    |> List.map @@ fun (c : review_comment) ->
       Format.asprintf "%a %s%a" Review_comment_no.pp c.n c.body
         (Format.pp_print_option (fun ppf ->
              Format.fprintf ppf ", batch %a" Batch_no.pp))
         c.batch);
  Alcotest.(check (list (option string)))
    "batches" [ Some "a review" ]
    (List.map
       (fun (b : batch) ->
         Option.map (fun (c : review_comment) -> c.body) b.comment)
       r.batches)

let a_review_comment_keeps_an_approval () =
  with_repo @@ fun dir ->
  let rid = request dir in
  ignore (submit ~verdict:`Approve you dir rid);
  as_ agent dir @@ fun session ->
  ignore (Reviews.comment session rid ~body:"thanks");
  Alcotest.check string "still approved" "approve"
    (verdict_name (Reviews.show session rid).latest_verdict)

let a_review_comment_on_a_closed_review_fails () =
  with_repo @@ fun dir ->
  let rid = request dir in
  as_ agent dir (fun session -> ignore (Reviews.close session rid `Cancelled));
  expect_error "review_closed" @@ fun () ->
  as_ you dir (fun session -> Reviews.comment session rid ~body:"too late")

let discarding_an_entry () =
  with_repo @@ fun dir ->
  let rid = request dir in
  as_ you dir (fun session ->
      let e = Drafts.comment session rid (new_thread (lines 1 1)) in
      ignore (Drafts.comment session rid (new_thread (lines 2 2)));
      let left = Drafts.discard session rid e.id in
      Alcotest.check int "left" 1 (List.length left.entries));
  ignore (submit you dir rid);
  as_ you dir @@ fun session ->
  Alcotest.check strings "the kept thread" [ "two changed" ]
    (List.map (fun (t : thread) -> t.quoted) (Reviews.threads session rid None))

let discarding_an_unknown_entry_fails () =
  with_repo @@ fun dir ->
  let rid = request dir in
  expect_error "draft_entry_not_found" @@ fun () ->
  as_ you dir @@ fun session ->
  Drafts.discard session rid (Draft_entry_id.of_int 7)

let discarding_someone_elses_entry_fails () =
  with_repo @@ fun dir ->
  let rid = request dir in
  let e =
    as_ you dir @@ fun session ->
    Drafts.comment session rid (new_thread (lines 1 1))
  in
  expect_error "draft_entry_not_found" @@ fun () ->
  as_ agent dir (fun session -> Drafts.discard session rid e.id)

let replying_to_an_unknown_thread_fails () =
  with_repo @@ fun dir ->
  let rid = request dir in
  expect_error "thread_not_found" @@ fun () ->
  as_ you dir @@ fun session ->
  Drafts.reply session rid (Thread_no.of_int 3) ~body:"hm" ~suggestion:None

let replying_to_a_drafted_thread_fails () =
  with_repo @@ fun dir ->
  let rid = request dir in
  as_ you dir (fun session ->
      ignore (Drafts.comment session rid (new_thread (lines 1 1))));
  expect_error "thread_not_found" @@ fun () ->
  as_ you dir @@ fun session ->
  Drafts.reply session rid (Thread_no.of_int 1) ~body:"hm" ~suggestion:None

let editing_replaces_the_text_of_an_entry () =
  with_thread @@ fun dir rid tn ->
  as_ you dir (fun session ->
      let edit (e : draft_entry) body =
        let edited = Drafts.edit session rid e.id ~body in
        Alcotest.(check bool)
          "the same entry" true
          (Draft_entry_id.equal e.id edited.id)
      in
      edit (Drafts.reply session rid tn ~body:"teh" ~suggestion:None) "the";
      edit (Drafts.set_state session rid tn `Resolved ~body:None) "done";
      edit (Drafts.comment session rid (new_thread (lines 1 1))) "why not?");
  ignore (submit you dir rid);
  as_ agent dir (fun session ->
      Alcotest.(check (list strings))
        "comments"
        [ [ "why?"; "the"; "done" ]; [ "why not?" ] ]
        (List.map
           (fun (t : thread) ->
             List.map (fun (c : comment) -> c.body) t.comments)
           (Reviews.threads session rid None)));
  Alcotest.check string "the change is still made" "resolved"
    (state_of you dir rid tn)

let edit_entry who dir rid id =
  as_ who dir (fun session -> Drafts.edit session rid id ~body:"x")

let editing_someone_elses_entry_fails () =
  with_repo @@ fun dir ->
  let rid = request dir in
  let e =
    as_ you dir @@ fun session ->
    Drafts.comment session rid (new_thread (lines 1 1))
  in
  expect_error "draft_entry_not_found" @@ fun () ->
  edit_entry agent dir rid e.id

let editing_a_submitted_entry_fails () =
  with_repo @@ fun dir ->
  let rid = request dir in
  let e =
    as_ you dir @@ fun session ->
    Drafts.comment session rid (new_thread (lines 1 1))
  in
  ignore (submit you dir rid);
  expect_error "draft_entry_not_found" @@ fun () -> edit_entry you dir rid e.id

let editing_on_a_closed_review_fails () =
  with_repo @@ fun dir ->
  let rid = request dir in
  let e =
    as_ you dir @@ fun session ->
    Drafts.comment session rid (new_thread (lines 1 1))
  in
  as_ agent dir (fun session -> ignore (Reviews.close session rid `Cancelled));
  expect_error "review_closed" (fun () -> edit_entry you dir rid e.id)

let comments_follow_publish_order () =
  with_thread @@ fun dir rid tn ->
  as_ you dir (fun session ->
      ignore
        (Drafts.reply session rid tn ~body:"drafted first" ~suggestion:None));
  as_ agent dir (fun session ->
      ignore
        (Drafts.reply session rid tn ~body:"published first" ~suggestion:None));
  ignore (submit agent dir rid);
  ignore (submit you dir rid);
  as_ agent dir @@ fun session ->
  let t = List.hd (Reviews.threads session rid None) in
  Alcotest.check strings "comments"
    [ "why?"; "published first"; "drafted first" ]
    (List.map (fun (c : comment) -> c.body) t.comments)

(* Lines *)

let backwards_range_fails () =
  with_repo @@ fun dir ->
  let rid = request dir in
  expect_error "invalid_line_range" @@ fun () ->
  as_ you dir @@ fun session ->
  Drafts.comment session rid (new_thread (lines 3 2))

let lines_past_the_end_fail () =
  with_repo @@ fun dir ->
  let rid = request dir in
  expect_error "lines_out_of_range" @@ fun () ->
  as_ you dir @@ fun session ->
  Drafts.comment session rid (new_thread (lines 4 5))

let old_side_has_the_base_file () =
  with_repo @@ fun dir ->
  let rid = request dir in
  as_ you dir (fun session ->
      let e = Drafts.comment session rid (new_thread ~side:`Old (lines 2 2)) in
      Alcotest.check string "quoted" "two" (started e).quoted);
  expect_error "lines_out_of_range" @@ fun () ->
  as_ you dir @@ fun session ->
  Drafts.comment session rid (new_thread ~side:`Old (lines 4 4))

let missing_path_fails () =
  with_repo @@ fun dir ->
  let rid = request dir in
  expect_error "path_not_in_snapshot" @@ fun () ->
  as_ you dir @@ fun session ->
  Drafts.comment session rid (new_thread ~path:"nope.txt" (lines 1 1))

let a_drafted_thread_keeps_its_snapshot () =
  with_repo @@ fun dir ->
  let rid = request dir in
  as_ you dir (fun session ->
      ignore (Drafts.comment session rid (new_thread (lines 2 2))));
  sh dir "printf 'one\n' > a.txt && git commit -q -am more";
  ignore (submit you dir rid);
  as_ you dir @@ fun session ->
  let t = List.hd (Reviews.threads session rid None) in
  Alcotest.check int "snapshot" 1 (Snapshot_no.to_int t.snapshot);
  Alcotest.check string "anchor" "outdated" (anchor_name t.anchor)

let a_thread_survives_its_commits_being_pruned () =
  with_thread @@ fun dir rid _ ->
  let old_head = git_out dir [ "rev-parse"; "HEAD" ] in
  sh dir "git commit -q --amend -m 'change, reworded'";
  as_ you dir (fun session -> ignore (Reviews.show session rid));
  sh dir
    "git reflog expire --expire-unreachable=now --all && git gc -q --prune=now";
  sh dir (Format.asprintf "! git cat-file -e %s^{commit}" old_head);
  as_ you dir @@ fun session ->
  let t = List.hd (Reviews.threads session rid None) in
  Alcotest.check string "anchor" "outdated" (anchor_name t.anchor)

let where : anchor -> string =
  let lines ppf (l : current_lines) =
    Format.fprintf ppf "%a:%a-%a" Path.pp l.path Line.pp l.line_start Line.pp
      l.line_end
  in
  function
  | `Current l -> Format.asprintf "%a" lines l
  | `Modified l -> Format.asprintf "modified %a" lines l
  | `Outdated -> "outdated"

let current_lines who dir rid =
  as_ who dir @@ fun session ->
  where (List.hd (Reviews.threads session rid None)).anchor

let a_thread_follows_its_lines_down () =
  with_thread @@ fun dir rid _ ->
  write dir "a.txt" {|zero
one
two changed
three
four
|};
  sh dir "git commit -q -am 'add a line above'";
  Alcotest.check string "moved" "a.txt:3-3" (current_lines you dir rid)

let a_change_to_its_lines_modifies_a_thread () =
  with_thread @@ fun dir rid _ ->
  write dir "a.txt" {|zero
one
two changed again
three
four
|};
  sh dir "git commit -q -am 'change line 2, add a line above'";
  Alcotest.check string "modified" "modified a.txt:3-3"
    (current_lines you dir rid)

let deleting_its_lines_outdates_a_thread () =
  with_thread @@ fun dir rid _ ->
  write dir "a.txt" {|one
three
four
|};
  sh dir "git commit -q -am 'delete line 2'";
  Alcotest.check string "outdated" "outdated" (current_lines you dir rid)

let a_change_elsewhere_in_the_file_keeps_a_thread () =
  with_thread @@ fun dir rid _ ->
  write dir "a.txt" {|one
two changed
three
four, edited
|};
  sh dir "git commit -q -am 'change line 4'";
  Alcotest.check string "kept" "a.txt:2-2" (current_lines you dir rid)

let a_thread_follows_its_file_through_a_rename () =
  with_thread @@ fun dir rid _ ->
  sh dir "git mv a.txt c.txt";
  write dir "c.txt" {|zero
one
two changed
three
four
|};
  sh dir "git commit -q -am 'rename a to c, add a line above'";
  Alcotest.check string "followed" "c.txt:3-3" (current_lines you dir rid)

let a_deleted_file_outdates_its_threads () =
  with_thread @@ fun dir rid _ ->
  sh dir "git rm -q a.txt && git commit -q -m 'delete a'";
  Alcotest.check string "outdated" "outdated" (current_lines you dir rid)

(* Where each new thread [you] have drafted is, after drafting one on line 2
   and one on line 4, running [push] and committing. *)
let drafted_then push =
  with_repo @@ fun dir ->
  let rid = request dir in
  as_ you dir (fun session ->
      ignore (Drafts.comment session rid (new_thread (lines 2 2)));
      ignore (Drafts.comment session rid (new_thread (lines 4 4))));
  push dir;
  sh dir "git add -A && git commit -q -m next";
  as_ you dir @@ fun session ->
  let entries = (Drafts.show session rid).entries in
  Alcotest.(check (list int))
    "still drafted on snapshot 1" [ 1; 1 ]
    (List.map (fun (e : draft_entry) -> Snapshot_no.to_int e.snapshot) entries);
  List.map (fun e -> where (started e).anchor) entries

let a_drafted_thread_follows_its_lines () =
  Alcotest.check strings "each followed on its own"
    [ "c.txt:3-3"; "modified c.txt:5-5" ]
    ( drafted_then @@ fun dir ->
      sh dir "git mv a.txt c.txt";
      write dir "c.txt" {|zero
one
two changed
three
four, edited
|} )

let a_deleted_file_outdates_drafted_threads () =
  Alcotest.check strings "outdated" [ "outdated"; "outdated" ]
    (drafted_then (fun dir -> sh dir "git rm -q a.txt"))

let editing_an_entry_keeps_where_it_is () =
  with_repo @@ fun dir ->
  let rid = request dir in
  let e =
    as_ you dir @@ fun session ->
    Drafts.comment session rid (new_thread (lines 2 2))
  in
  Alcotest.check string "drafted" "a.txt:2-2" (where (started e).anchor);
  write dir "a.txt" {|zero
one
two changed
three
four
|};
  sh dir "git commit -q -am 'add a line above'";
  as_ you dir @@ fun session ->
  ignore (Drafts.show session rid);
  let edited = Drafts.edit session rid e.id ~body:"why not?" in
  Alcotest.check string "followed" "a.txt:3-3" (where (started edited).anchor)

(* Roles and states *)

let only_reviewers_approve () =
  with_repo @@ fun dir ->
  let rid = request dir in
  expect_error "reviewer_only" @@ fun () ->
  submit ~verdict:`Approve agent dir rid

let only_the_author_addresses () =
  with_thread @@ fun dir rid tn ->
  expect_error "author_only" @@ fun () ->
  as_ you dir @@ fun session ->
  Drafts.set_state session rid tn `Addressed ~body:None

let only_reviewers_resolve () =
  with_thread @@ fun dir rid tn ->
  expect_error "reviewer_only" @@ fun () ->
  as_ agent dir @@ fun session ->
  Drafts.set_state session rid tn `Resolved ~body:None

let state_of_review who dir rid =
  as_ who dir (fun session -> state_name (Reviews.show session rid).state)

let latest_verdict_of who dir rid =
  as_ who dir (fun session ->
      verdict_name (Reviews.show session rid).latest_verdict)

let body_of_review who dir rid =
  as_ who dir (fun session -> (Reviews.show session rid).body)

let the_author_edits_the_description () =
  with_repo @@ fun dir ->
  let rid = request dir in
  let edited =
    as_ agent dir (fun session -> Reviews.edit session rid ~body:"Why")
  in
  Alcotest.check string "returned" "Why" edited.body;
  Alcotest.check string "read by a reviewer" "Why" (body_of_review you dir rid);
  Alcotest.check strings "no event" [ "snapshot" ]
    (as_ you dir (fun session -> kinds (Events.pending session rid)))

let only_the_author_edits_the_description () =
  with_repo @@ fun dir ->
  let rid = request dir in
  expect_error "author_only" (fun () ->
      as_ you dir (fun session -> Reviews.edit session rid ~body:"Why"));
  Alcotest.check string "unchanged" "" (body_of_review you dir rid)

let editing_a_closed_reviews_description_fails () =
  with_repo @@ fun dir ->
  let rid = request dir in
  ignore (as_ agent dir (fun session -> Reviews.close session rid `Cancelled));
  expect_error "review_closed" @@ fun () ->
  as_ agent dir (fun session -> Reviews.edit session rid ~body:"Why")

let editing_a_missing_review_fails () =
  with_repo @@ fun dir ->
  expect_error "review_not_found" @@ fun () ->
  as_ agent dir @@ fun session ->
  Reviews.edit session (Review_id.of_int 1) ~body:"Why"

let the_author_closes () =
  with_repo @@ fun dir ->
  let rid = request dir in
  ignore (as_ agent dir (fun session -> Reviews.close session rid `Cancelled));
  Alcotest.check string "state" "cancelled" (state_of_review you dir rid)

let a_reviewer_closes () =
  with_repo @@ fun dir ->
  let rid = request dir in
  ignore (as_ you dir (fun session -> Reviews.close session rid `Cancelled));
  Alcotest.check string "state" "cancelled" (state_of_review agent dir rid);
  Alcotest.check strings "the author sees it" [ "closed" ]
    ( as_ agent dir @@ fun session ->
      let seen = ref [] in
      Events.watch session rid Once (fun e -> seen := e :: !seen);
      kinds (List.rev !seen) )

let an_approved_review_closes () =
  with_repo @@ fun dir ->
  let rid = request dir in
  ignore (submit ~verdict:`Approve you dir rid);
  ignore (as_ agent dir (fun session -> Reviews.close session rid `Merged));
  Alcotest.check string "state" "merged" (state_of_review you dir rid);
  Alcotest.check string "still approved" "approve"
    (latest_verdict_of you dir rid)

let a_comment_keeps_the_latest_verdict () =
  with_repo @@ fun dir ->
  let rid = request dir in
  let check what expected =
    Alcotest.check string what expected (latest_verdict_of agent dir rid);
    Alcotest.check string what "open" (state_of_review agent dir rid)
  in
  check "requested" "none";
  ignore (submit ~verdict:`Approve you dir rid);
  check "approved" "approve";
  as_ you dir (fun session ->
      ignore (Drafts.submit session rid None ~body:(Some "Nice")));
  check "commented" "approve";
  ignore (submit ~verdict:`Request_changes you dir rid);
  check "changes requested" "request_changes"

let closing_releases_the_branch () =
  with_repo @@ fun dir ->
  Review_outcome.all
  |> List.iter @@ fun outcome ->
     let rid = request dir in
     ignore (submit ~verdict:`Approve you dir rid);
     expect_error "open_review_exists" (fun () -> request dir);
     ignore (as_ agent dir (fun session -> Reviews.close session rid outcome))

let closer who dir rid =
  as_ who dir @@ fun session ->
  Option.map
    (fun (c : closure) -> Author.to_string c.by.name)
    (Review_state.closure (Reviews.show session rid).state)

(* A time as the store keeps it, to microseconds. *)
let stored t = Time.of_string (Time.to_string t)

let closing_records_who_and_when () =
  with_repo @@ fun dir ->
  let rid = request dir in
  Alcotest.check (Alcotest.option string) "open" None (closer you dir rid);
  let before = stored (Time.now ()) in
  let review =
    as_ you dir (fun session -> Reviews.close session rid `Cancelled)
  in
  let after = Time.now () in
  (match review.state with
  | `Closed c ->
      Alcotest.check string "outcome" "cancelled"
        (Review_outcome.to_string c.outcome);
      Alcotest.check string "by" "you" (Author.to_string c.by.name);
      Alcotest.(check bool)
        "at" true
        (Time.compare before c.at <= 0 && Time.compare c.at after <= 0)
  | `Open -> Alcotest.fail "expected who closed it");
  Alcotest.check (Alcotest.option string) "shown" (Some "you")
    (closer agent dir rid)

let the_closed_event_says_who () =
  with_repo @@ fun dir ->
  let rid = request dir in
  ignore (as_ you dir (fun session -> Reviews.close session rid `Cancelled));
  let seen = ref [] in
  as_ agent dir (fun session ->
      Events.watch session rid Once (fun e -> seen := e :: !seen));
  match !seen with
  | [ `Closed e ] ->
      Alcotest.check string "outcome" "cancelled"
        (Review_outcome.to_string e.outcome);
      Alcotest.check string "by" "you" (Author.to_string e.author.name)
  | _ -> Alcotest.fail "expected one closed event"

(* A database written before reviews kept who closed them: review 1 closed by
   [old], with its closed event, and review 2 open. *)
let closers_come_from_closed_events () =
  with_repo @@ fun dir ->
  let head = git_out dir [ "rev-parse"; "feature" ] in
  let base = git_out dir [ "rev-parse"; "main" ] in
  Eio_main.run (fun stdenv ->
      Eio.Switch.run @@ fun sw ->
      let db =
        Db.open_ ~sw
          ~stdenv:(stdenv :> Caqti_eio.stdenv)
          (Store.path ~common_dir:(git_dir dir))
      in
      let migrate target =
        match Migrator.run db Frozen ~target Migrations.all with
        | Ok () -> ()
        | Error _ -> Alcotest.failf "migrating to version %d failed" target
      in
      migrate 3;
      Db.write db (fun tx ->
          Db.exec_script tx
            (Format.asprintf
               {|INSERT INTO authors (name, kind) VALUES ('old', 'person');
INSERT INTO reviews (id, title, body, author, branch, base, state, created_at) VALUES
  (1, 'Closed', '', 'old', 'feature', 'main', 'closed', '2026-01-01T00:00:00.000000Z'),
  (2, 'Open', '', 'old', 'feature', 'main', 'open', '2026-01-01T00:00:00.000000Z');
INSERT INTO revisions (review, n, base, head, seen_at) VALUES
  (1, 1, '%s', '%s', '2026-01-01T00:00:00.000000Z'),
  (2, 1, '%s', '%s', '2026-01-01T00:00:00.000000Z');
INSERT INTO events (review, kind, author, occurred_at)
  VALUES (1, 'closed', 'old', '2026-01-02T00:00:00.000000Z');|}
               base head base head));
      migrate 4;
      migrate 3;
      migrate 4;
      Db.close db);
  as_ you dir @@ fun session ->
  (match
     Review_state.closure (Reviews.show session (Review_id.of_int 1)).state
   with
  | Some c ->
      Alcotest.check string "by" "old" (Author.to_string c.by.name);
      Alcotest.check string "at" "2026-01-02T00:00:00.000000Z"
        (Time.to_string c.at)
  | None -> Alcotest.fail "expected who closed review 1");
  Alcotest.(check bool)
    "an open review has no closer" true
    (Option.is_none
       (Review_state.closure (Reviews.show session (Review_id.of_int 2)).state))

(* Run [sql] on the repository's store, as something other than git-nit
   might. *)
let tamper dir sql =
  Eio_main.run @@ fun stdenv ->
  Eio.Switch.run @@ fun sw ->
  let db =
    Db.open_ ~sw
      ~stdenv:(stdenv :> Caqti_eio.stdenv)
      (Store.path ~common_dir:(git_dir dir))
  in
  Db.write db (fun tx -> Db.exec_script tx sql);
  Db.close db

let request_on dir branch =
  sh dir (Format.asprintf "git branch %s feature" branch);
  as_ agent dir @@ fun session ->
  (Reviews.request session ~head:branch ~title:branch ~body:"" ~base:"main" ())
    .id

(* Reviews 1 to [n], in the order they were requested. *)
let with_reviews n f =
  with_repo @@ fun dir ->
  List.init n (fun i -> Format.asprintf "topic-%d" (i + 1))
  |> List.iter (fun branch -> ignore (request_on dir branch : Review_id.t));
  f dir

let listed (page : review_page) =
  List.map (fun (r : review_summary) -> Review_id.to_int r.id) page.reviews

let list_as_you ?state ?order ?after ?limit dir =
  as_ you dir (fun session ->
      Reviews.list session ?state ?order ?after ?limit ())

let ints = Alcotest.(list int)

let orders : Review_order.t list =
  Review_sort.all
  |> List.concat_map (fun sort ->
      Direction.all
      |> List.map (fun direction : Review_order.t -> { sort; direction }))

(* Every page of a list, following its cursors. *)
let pages ?state dir order ~limit =
  as_ you dir @@ fun session ->
  let rec from after =
    let page = Reviews.list session ?state ~order ?after ~limit () in
    listed page
    :: (match page.next with None -> [] | Some _ as next -> from next)
  in
  from None

let the_newest_review_comes_first () =
  with_reviews 3 @@ fun dir ->
  Alcotest.check ints "by default" [ 3; 2; 1 ] (listed (list_as_you dir));
  Alcotest.check ints "oldest first" [ 1; 2; 3 ]
    (listed (list_as_you dir ~order:{ sort = Created; direction = Asc }))

let events_update_a_review () =
  with_reviews 3 @@ fun dir ->
  let updated () =
    listed (list_as_you dir ~order:{ sort = Updated; direction = Desc })
  in
  Alcotest.check ints "requested" [ 3; 2; 1 ] (updated ());
  as_ you dir (fun session ->
      ignore
        (Drafts.comment session (Review_id.of_int 1) (new_thread (lines 2 2))));
  Alcotest.check ints "a draft isn't an update" [ 3; 2; 1 ] (updated ());
  ignore (submit you dir (Review_id.of_int 1));
  Alcotest.check ints "a batch" [ 1; 3; 2 ] (updated ());
  sh dir "git checkout -q topic-2 && git commit -q --allow-empty -m more";
  Alcotest.check ints "a push the list itself finds" [ 2; 1; 3 ] (updated ());
  ignore
    (as_ you dir (fun s -> Reviews.close s (Review_id.of_int 3) `Cancelled));
  Alcotest.check ints "a closing" [ 3; 2; 1 ] (updated ());
  Alcotest.check ints "the order of requests stays" [ 3; 2; 1 ]
    (listed (list_as_you dir))

let pages_hold_every_review_once () =
  with_reviews 5 @@ fun dir ->
  let check what =
    orders
    |> List.iter @@ fun order ->
       let whole = listed (list_as_you dir ~order) in
       Alcotest.(check (list ints))
         what
         [
           List.take 2 whole; List.take 2 (List.drop 2 whole); List.drop 4 whole;
         ]
         (pages dir order ~limit:2)
  in
  check "different times";
  tamper dir
    "UPDATE reviews SET created_at = '2026-01-01T00:00:00.000000Z', updated_at \
     = '2026-01-01T00:00:00.000000Z'";
  check "the same time"

let a_full_last_page_has_no_next () =
  with_reviews 4 @@ fun dir ->
  Alcotest.(check (list ints))
    "pages"
    [ [ 4; 3 ]; [ 2; 1 ] ]
    (pages dir Review_order.default ~limit:2)

let a_new_review_does_not_shift_pages () =
  with_reviews 4 @@ fun dir ->
  let first = list_as_you dir ~limit:2 in
  ignore (request_on dir "later");
  Alcotest.check ints "first" [ 4; 3 ] (listed first);
  Alcotest.check ints "second" [ 2; 1 ]
    (listed (list_as_you dir ?after:first.next ~limit:2))

let a_state_has_pages_of_its_own () =
  with_reviews 5 @@ fun dir ->
  as_ you dir (fun session ->
      [ 1; 3; 5 ]
      |> List.iter @@ fun n ->
         ignore (Reviews.close session (Review_id.of_int n) `Cancelled));
  orders
  |> List.iter (fun order ->
      let whole = listed (list_as_you dir ~state:`Cancelled ~order) in
      Alcotest.check ints "only cancelled" [ 1; 3; 5 ]
        (List.sort Int.compare whole);
      Alcotest.(check (list ints))
        "pages"
        [ List.take 2 whole; List.drop 2 whole ]
        (pages dir order ~state:`Cancelled ~limit:2))

let counts_follow_each_review () =
  with_reviews 3 @@ fun dir ->
  let check what expected =
    let { open_; merged; cancelled } : review_counts =
      as_ you dir Reviews.counts
    in
    Alcotest.check ints what expected [ open_; merged; cancelled ]
  in
  let close n outcome =
    ignore
      (as_ you dir (fun session ->
           Reviews.close session (Review_id.of_int n) outcome))
  in
  check "requested" [ 3; 0; 0 ];
  ignore (submit ~verdict:`Approve you dir (Review_id.of_int 1));
  check "approved" [ 3; 0; 0 ];
  close 1 `Merged;
  check "merged" [ 2; 1; 0 ];
  close 2 `Cancelled;
  check "cancelled" [ 1; 1; 1 ]

let a_latest_verdict_has_pages_of_its_own () =
  with_reviews 5 @@ fun dir ->
  [ 1; 3; 5 ]
  |> List.iter (fun n ->
      ignore (submit ~verdict:`Approve you dir (Review_id.of_int n)));
  ignore (submit ~verdict:`Request_changes you dir (Review_id.of_int 2));
  ignore
    (as_ you dir (fun session ->
         Reviews.close session (Review_id.of_int 5) `Merged));
  let list ?state ?latest_verdict ?after ?limit () =
    as_ you dir @@ fun session ->
    Reviews.list session ?state ?latest_verdict ?after ?limit ()
  in
  Alcotest.check ints "approved" [ 5; 3; 1 ]
    (listed (list ~latest_verdict:(Some `Approve) ()));
  Alcotest.check ints "changes requested" [ 2 ]
    (listed (list ~latest_verdict:(Some `Request_changes) ()));
  Alcotest.check ints "open and approved" [ 3; 1 ]
    (listed (list ~state:`Open ~latest_verdict:(Some `Approve) ()));
  Alcotest.check ints "no verdict yet" [ 4 ]
    (listed (list ~latest_verdict:None ()));
  let paged ?state () =
    let first = list ?state ~latest_verdict:(Some `Approve) ~limit:1 () in
    let second =
      list ?state ~latest_verdict:(Some `Approve) ?after:first.next ~limit:1 ()
    in
    listed first @ listed second
  in
  Alcotest.check ints "a page at a time" [ 5; 3 ] (paged ());
  Alcotest.check ints "in a state" [ 3; 1 ] (paged ~state:`Open ())

let a_cursor_is_for_its_own_sort () =
  with_reviews 2 @@ fun dir ->
  let first = list_as_you dir ~limit:1 in
  match
    list_as_you dir ?after:first.next
      ~order:{ sort = Updated; direction = Desc }
  with
  | _ -> Alcotest.fail "expected the cursor to be refused"
  | exception Invalid_argument _ -> ()

let expect_broken_row what f =
  match f () with
  | _ -> Alcotest.failf "expected reading %s to fail" what
  | exception Caqti.Error.Exn _ -> ()

let a_closed_state_needs_a_closer () =
  with_repo @@ fun dir ->
  let rid = request dir in
  ignore (as_ you dir (fun session -> Reviews.close session rid `Cancelled));
  tamper dir "UPDATE reviews SET closed_by = NULL, closed_at = NULL";
  expect_broken_row "a closed review with no closer" @@ fun () ->
  as_ you dir (fun session -> Reviews.show session rid)

let an_open_state_has_no_closer () =
  with_repo @@ fun dir ->
  let rid = request dir in
  ignore (as_ you dir (fun session -> Reviews.close session rid `Cancelled));
  tamper dir "UPDATE reviews SET state = 'open'";
  expect_broken_row "an open review with a closer" @@ fun () ->
  as_ you dir (fun session -> Reviews.show session rid)

let closing_twice_fails () =
  with_repo @@ fun dir ->
  let rid = request dir in
  ignore (as_ agent dir (fun session -> Reviews.close session rid `Cancelled));
  expect_error "review_closed" @@ fun () ->
  as_ you dir (fun session -> Reviews.close session rid `Cancelled)

let closing_a_missing_review_fails () =
  with_repo @@ fun dir ->
  ignore (request dir);
  expect_error "review_not_found" @@ fun () ->
  as_ you dir (fun session ->
      Reviews.close session (Review_id.of_int 2) `Cancelled)

let bodies who dir rid tn =
  as_ who dir @@ fun session ->
  List.map
    (fun (c : comment) -> c.body)
    (Reviews.thread session rid tn).comments

let reopening_an_open_thread_changes_nothing () =
  with_thread @@ fun dir rid tn ->
  as_ you dir (fun session ->
      ignore (Drafts.set_state session rid tn `Open ~body:(Some "still open")));
  Alcotest.check strings "no conflicts" [] (conflicts (submit you dir rid));
  Alcotest.check string "state" "open" (state_of agent dir rid tn);
  Alcotest.check strings "comments" [ "why?"; "still open" ]
    (bodies agent dir rid tn)

let addressing_twice_in_a_draft_changes_nothing () =
  with_thread @@ fun dir rid tn ->
  as_ agent dir (fun session ->
      ignore (Drafts.set_state session rid tn `Addressed ~body:None);
      ignore (Drafts.set_state session rid tn `Addressed ~body:None));
  Alcotest.check strings "no conflicts" [] (conflicts (submit agent dir rid));
  Alcotest.check string "state" "addressed" (state_of you dir rid tn)

let addressing_a_resolved_thread_fails () =
  with_thread @@ fun dir rid tn ->
  as_ you dir (fun session ->
      ignore (Drafts.set_state session rid tn `Resolved ~body:None));
  ignore (submit you dir rid);
  expect_error "invalid_thread_transition" @@ fun () ->
  as_ agent dir @@ fun session ->
  Drafts.set_state session rid tn `Addressed ~body:None

let a_draft_can_move_a_thread_twice () =
  with_thread @@ fun dir rid tn ->
  as_ you dir (fun session ->
      ignore (Drafts.set_state session rid tn `Resolved ~body:None);
      ignore
        (Drafts.set_state session rid tn `Open ~body:(Some "on second thought")));
  Alcotest.check strings "no conflicts" [] (conflicts (submit you dir rid));
  Alcotest.check string "state" "open" (state_of agent dir rid tn)

let a_closed_review_takes_nothing () =
  with_repo @@ fun dir ->
  let rid = request dir in
  as_ agent dir (fun session -> ignore (Reviews.close session rid `Cancelled));
  expect_error "review_closed" @@ fun () ->
  as_ you dir @@ fun session ->
  Drafts.comment session rid (new_thread (lines 1 1))

let a_review_closed_before_submit_rejects_the_draft () =
  with_repo @@ fun dir ->
  let rid = request dir in
  as_ you dir (fun session ->
      ignore (Drafts.comment session rid (new_thread (lines 1 1))));
  as_ agent dir (fun session -> ignore (Reviews.close session rid `Cancelled));
  expect_error "review_closed" (fun () -> submit you dir rid)

let the_review_loop () =
  with_repo @@ fun dir ->
  let rid = request dir in
  as_ you dir (fun session ->
      ignore (Drafts.comment session rid (new_thread (lines 2 2))));
  ignore (submit ~verdict:`Request_changes you dir rid);
  let tn = Thread_no.of_int 1 in
  sh dir
    "printf 'one\ntwo fixed\nthree\nfour\n' > a.txt && git commit -q -am fix";
  as_ agent dir (fun session ->
      let e = Drafts.set_state session rid tn `Addressed ~body:(Some "fixed") in
      Alcotest.check int "addressed as of" 2 (Snapshot_no.to_int e.snapshot));
  Alcotest.check string "still open until submitted" "open"
    (state_of you dir rid tn);
  ignore (submit agent dir rid);
  as_ you dir (fun session ->
      Alcotest.check strings "events"
        [ "snapshot"; "snapshot"; "comment"; "addressed" ]
        (kinds (Events.pending session rid));
      let seen = List.hd (Reviews.threads session rid None) in
      Alcotest.check string "state" "addressed"
        (Thread_state.to_string seen.state);
      Alcotest.(check (option int))
        "addressed in" (Some 2)
        (Option.map Snapshot_no.to_int seen.addressed_in);
      Alcotest.check string "anchor" "modified" (anchor_name seen.anchor);
      ignore (Drafts.set_state session rid tn `Resolved ~body:None));
  ignore (submit ~verdict:`Approve you dir rid);
  as_ agent dir (fun session ->
      Alcotest.check string "review" "approve"
        (verdict_name (Reviews.show session rid).latest_verdict);
      ignore (Reviews.close session rid `Merged));
  Alcotest.check string "thread" "resolved" (state_of agent dir rid tn)

let threads_on_unchanged_files_stay_current () =
  with_repo @@ fun dir ->
  let rid = request dir in
  as_ you dir (fun session ->
      ignore (Drafts.comment session rid (new_thread ~path:"b.txt" (lines 1 1))));
  ignore (submit you dir rid);
  sh dir "printf 'one\n' > a.txt && git commit -q -am more";
  as_ you dir @@ fun session ->
  let t = List.hd (Reviews.threads session rid None) in
  Alcotest.check string "anchor" "current" (anchor_name t.anchor)

let watch_once_returns_waiting_events () =
  with_repo @@ fun dir ->
  let rid = request dir in
  as_ you dir @@ fun session ->
  let seen = ref [] in
  Events.watch session rid Once (fun e -> seen := e :: !seen);
  Alcotest.check strings "events" [ "snapshot" ] (kinds !seen)

exception Not_printed

let watch_repeats_an_event_that_was_not_printed () =
  with_repo @@ fun dir ->
  let rid = request dir in
  ignore (submit ~verdict:`Approve you dir rid);
  ignore (as_ you dir (fun session -> Reviews.close session rid `Cancelled));
  as_ agent dir @@ fun session ->
  let seen = ref [] in
  let print_only_one e =
    if !seen <> [] then raise Not_printed;
    seen := [ e ]
  in
  Alcotest.check_raises "the second isn't printed" Not_printed (fun () ->
      Events.watch session rid Once print_only_one);
  Alcotest.check strings "the first was" [ "approved" ] (kinds !seen);
  Alcotest.check strings "only the second comes again" [ "closed" ]
    (kinds (Events.pending session rid))

(* Submitting after someone else acted *)

let an_overtaken_state_change_conflicts () =
  with_thread @@ fun dir rid tn ->
  as_ agent dir (fun session ->
      ignore (Drafts.set_state session rid tn `Addressed ~body:(Some "done")));
  as_ you dir (fun session ->
      ignore (Drafts.set_state session rid tn `Resolved ~body:None));
  ignore (submit you dir rid);
  let s = submit agent dir rid in
  Alcotest.check strings "conflicts" [ "addressed/resolved/you" ] (conflicts s);
  Alcotest.check string "state" "resolved" (state_of you dir rid tn);
  as_ you dir @@ fun session ->
  let t = List.hd (Reviews.threads session rid None) in
  Alcotest.check strings "the comment was posted" [ "why?"; "done" ]
    (List.map (fun (c : comment) -> c.body) t.comments)

let a_change_already_made_counts_as_applied () =
  with_thread @@ fun dir rid tn ->
  as_ you dir (fun session ->
      ignore (Drafts.set_state session rid tn `Resolved ~body:None));
  as_ carol dir (fun session ->
      ignore (Drafts.set_state session rid tn `Resolved ~body:None));
  ignore (submit you dir rid);
  let s = submit carol dir rid in
  Alcotest.check strings "no conflicts" [] (conflicts s);
  Alcotest.check string "state" "resolved" (state_of you dir rid tn);
  Alcotest.check int "the batch is still recorded" 3 (Batch_no.to_int s.batch.n)

let a_change_still_valid_after_another_applies () =
  with_thread @@ fun dir rid tn ->
  as_ agent dir (fun session ->
      ignore (Drafts.set_state session rid tn `Addressed ~body:None));
  ignore (submit agent dir rid);
  as_ you dir (fun session ->
      ignore (Drafts.set_state session rid tn `Open ~body:(Some "not quite")));
  as_ carol dir (fun session ->
      ignore (Drafts.set_state session rid tn `Resolved ~body:None));
  ignore (submit you dir rid);
  Alcotest.check strings "no conflicts" [] (conflicts (submit carol dir rid));
  Alcotest.check string "state" "resolved" (state_of you dir rid tn)

(* JSON *)

let member k json = Yojson.Safe.Util.member k json
let field k json = Yojson.Safe.to_string (member k json)
let keys json = Yojson.Safe.Util.keys json

let json_shape () =
  with_repo @@ fun dir ->
  let rid = request dir in
  as_ you dir (fun session ->
      let e = Drafts.comment session rid (new_thread (lines 2 3)) in
      let j = Yojson.Safe.from_string (Api_j.string_of_draft_entry e) in
      let start = member "action" j in
      Alcotest.check string "action's kind" {|"start_thread"|}
        (field "kind" start);
      Alcotest.check string "line_end" "3" (field "line_end" start);
      Alcotest.check string "no suggestion" "null" (field "suggestion" start));
  ignore (submit you dir rid);
  as_ agent dir @@ fun session ->
  let t = List.hd (Reviews.threads session rid None) in
  let j = Yojson.Safe.from_string (Api_j.string_of_thread t) in
  Alcotest.check string "state" {|"open"|} (field "state" j);
  Alcotest.(check (list string))
    "anchor is tagged by its kind" [ "current" ]
    (keys (member "anchor" j));
  match Events.pending session rid with
  | [ e ] ->
      let j = Yojson.Safe.from_string (Api_j.string_of_watch_event e) in
      Alcotest.(check (list string))
        "event's kind is beside its fields"
        [ "kind"; "review"; "batch"; "author"; "at"; "comment"; "thread" ]
        (keys j);
      Alcotest.check string "event's kind" {|"comment"|} (field "kind" j);
      Alcotest.(check bool)
        "round trip" true
        (Api_j.watch_event_of_string (Api_j.string_of_watch_event e) = e)
  | es -> Alcotest.failf "expected one event, got %d" (List.length es)

let transitions_of who dir rid tn =
  as_ who dir @@ fun session ->
  List.map Thread_state.to_string
    (Reviews.thread session rid tn).valid_transitions

let a_thread_offers_each_role_its_transitions () =
  with_thread @@ fun dir rid tn ->
  Alcotest.check strings "author on open" [ "addressed" ]
    (transitions_of agent dir rid tn);
  Alcotest.check strings "reviewer on open" [ "resolved" ]
    (transitions_of you dir rid tn);
  as_ agent dir (fun session ->
      ignore (Drafts.set_state session rid tn `Addressed ~body:None));
  ignore (submit agent dir rid);
  Alcotest.check strings "author on addressed" []
    (transitions_of agent dir rid tn);
  Alcotest.check strings "reviewer on addressed" [ "open"; "resolved" ]
    (transitions_of you dir rid tn)

let verdicts_of who dir rid =
  as_ who dir @@ fun session ->
  List.map Verdict.to_string (Reviews.show session rid).verdicts

let each_role_has_its_verdicts () =
  with_thread @@ fun dir rid _ ->
  Alcotest.check strings "author" [] (verdicts_of agent dir rid);
  Alcotest.check strings "reviewer"
    [ "approve"; "request_changes" ]
    (verdicts_of you dir rid);
  as_ agent dir (fun session -> ignore (Reviews.close session rid `Cancelled));
  Alcotest.check strings "closed" [] (verdicts_of you dir rid)

let review_transitions_of who dir rid =
  as_ who dir @@ fun session ->
  List.map Review_outcome.to_string (Reviews.show session rid).valid_transitions

let both_roles_may_close_until_it_is_closed () =
  with_repo @@ fun dir ->
  let rid = request dir in
  Alcotest.check strings "author" [ "merged"; "cancelled" ]
    (review_transitions_of agent dir rid);
  Alcotest.check strings "reviewer" [ "merged"; "cancelled" ]
    (review_transitions_of you dir rid);
  ignore (submit ~verdict:`Approve you dir rid);
  Alcotest.check strings "approved" [ "merged"; "cancelled" ]
    (review_transitions_of you dir rid);
  ignore (as_ you dir (fun session -> Reviews.close session rid `Cancelled));
  Alcotest.check strings "closed, author" []
    (review_transitions_of agent dir rid);
  Alcotest.check strings "closed, reviewer" []
    (review_transitions_of you dir rid)

let a_closed_review_offers_no_transitions () =
  with_thread @@ fun dir rid tn ->
  as_ agent dir (fun session -> ignore (Reviews.close session rid `Cancelled));
  Alcotest.check strings "reviewer" [] (transitions_of you dir rid tn);
  Alcotest.check strings "author" [] (transitions_of agent dir rid tn)

(* Viewed files *)

let blob dir spec = Blob_id.of_string (git_out dir [ "rev-parse"; spec ])

let shown_blobs : file_blobs -> string = function
  | `Added b -> Format.asprintf "added %a" Blob_id.pp b
  | `Deleted b -> Format.asprintf "deleted %a" Blob_id.pp b
  | `Changed { old_blob; new_blob } ->
      Format.asprintf "changed %a %a" Blob_id.pp old_blob Blob_id.pp new_blob

let shown_file (f : viewed_file) =
  Format.asprintf "%a %s" Path.pp f.path (shown_blobs f.blobs)

let shown_viewed (v : viewed_files) = List.map shown_file v.files

let viewed who dir rid =
  as_ who dir (fun session -> shown_viewed (Reviews.viewed session rid))

let a_txt dir : viewed_file =
  {
    path = Path.of_string "a.txt";
    blobs =
      `Changed
        {
          old_blob = blob dir "main:a.txt";
          new_blob = blob dir "feature:a.txt";
        };
  }

let mark who dir rid f =
  as_ who dir (fun session -> shown_viewed (Reviews.mark_viewed session rid f))

let a_mark_keeps_the_blobs_given () =
  with_repo @@ fun dir ->
  let rid = request dir in
  let a = shown_file (a_txt dir) in
  Alcotest.check strings "before" [] (viewed you dir rid);
  Alcotest.check strings "marking answers" [ a ] (mark you dir rid (a_txt dir));
  Alcotest.check strings "after" [ a ] (viewed you dir rid)

let marks_are_each_viewers_own () =
  with_repo @@ fun dir ->
  let rid = request dir in
  ignore (mark you dir rid (a_txt dir));
  Alcotest.check strings "someone else" [] (viewed carol dir rid);
  Alcotest.check strings "the author" [] (viewed agent dir rid)

let unmarking_a_file () =
  with_repo @@ fun dir ->
  let rid = request dir in
  ignore (mark you dir rid (a_txt dir));
  let unmark () =
    as_ you dir @@ fun session ->
    shown_viewed (Reviews.unmark_viewed session rid (Path.of_string "a.txt"))
  in
  Alcotest.check strings "unmarking answers" [] (unmark ());
  Alcotest.check strings "after" [] (viewed you dir rid);
  Alcotest.check strings "unmarking again" [] (unmark ())

let marking_again_replaces_the_blobs () =
  with_repo @@ fun dir ->
  let rid = request dir in
  ignore (mark you dir rid (a_txt dir));
  let again =
    {
      (a_txt dir) with
      blobs =
        `Changed
          {
            old_blob = blob dir "main:b.txt";
            new_blob = blob dir "feature:a.txt";
          };
    }
  in
  Alcotest.check strings "replaced"
    [ shown_file again ]
    (mark you dir rid again)

let added_and_deleted_files_keep_one_blob () =
  with_repo @@ fun dir ->
  let rid = request dir in
  let deleted : viewed_file =
    { path = Path.of_string "b.txt"; blobs = `Deleted (blob dir "main:b.txt") }
  in
  let added : viewed_file =
    { path = Path.of_string "c.txt"; blobs = `Added (blob dir "main:a.txt") }
  in
  ignore (mark you dir rid deleted);
  ignore (mark you dir rid added);
  Alcotest.check strings "both"
    [ shown_file deleted; shown_file added ]
    (viewed you dir rid)

let a_stored_mark_with_neither_blob_fails_to_read () =
  with_repo @@ fun dir ->
  let rid = request dir in
  sh dir
    {|sqlite3 .git/git-nit.db "INSERT INTO viewed_files (review, viewer, path, viewed_at) VALUES (1, 'you', 'a.txt', '2026-01-01T00:00:00Z')"|};
  match viewed you dir rid with
  | _ -> Alcotest.fail "expected reading the mark to fail"
  | exception Caqti.Error.Exn _ -> ()

let marking_in_an_unknown_review_fails () =
  with_repo @@ fun dir ->
  let missing = Review_id.of_int 9 in
  expect_error "review_not_found" (fun () -> mark you dir missing (a_txt dir));
  expect_error "review_not_found" (fun () -> viewed you dir missing);
  expect_error "review_not_found" @@ fun () ->
  as_ you dir @@ fun session ->
  Reviews.unmark_viewed session missing (Path.of_string "a.txt")

let suites =
  [
    ( "reviews",
      [
        case "request records the first snapshot"
          request_records_the_first_snapshot;
        case "the list counts threads by state" the_list_counts_threads_by_state;
        case "the newest review comes first" the_newest_review_comes_first;
        case "events update a review" events_update_a_review;
        case "pages hold every review once" pages_hold_every_review_once;
        case "a full last page has no next" a_full_last_page_has_no_next;
        case "a new review doesn't shift pages"
          a_new_review_does_not_shift_pages;
        case "a state has pages of its own" a_state_has_pages_of_its_own;
        case "counts follow each review" counts_follow_each_review;
        case "a latest verdict has pages of its own"
          a_latest_verdict_has_pages_of_its_own;
        case "a cursor is for its own sort" a_cursor_is_for_its_own_sort;
        case "request twice on a branch fails" request_twice_on_a_branch_fails;
        case "a batch keeps the snapshot it was submitted on"
          a_batch_keeps_the_snapshot_it_was_submitted_on;
        case "a rebase records the moved base" a_rebase_records_the_moved_base;
        case "a review whose base is gone moves to main"
          a_review_whose_base_is_gone_moves_to_main;
        case "a review whose base is gone moves before a push"
          a_review_whose_base_is_gone_moves_before_a_push;
        case "changing the base records a snapshot"
          changing_the_base_records_a_snapshot;
        case "the same base records nothing" the_same_base_records_nothing;
        case "a base must be another branch with shared history"
          a_base_must_be_another_branch_with_shared_history;
        case "only the author changes the base of an open review"
          only_the_author_changes_the_base_of_an_open_review;
        case "a review of its base fails" a_review_of_its_base_fails;
        case "a review with no base or main stays as it was"
          a_review_with_no_base_or_main_stays_as_it_was;
        case "a branch without shared history records no snapshot"
          a_branch_without_shared_history_records_no_snapshot;
        case "a stale base uses its upstream" a_stale_base_uses_its_upstream;
        case "unpushed base commits are not reviewed"
          unpushed_base_commits_are_not_reviewed;
        case "a missing upstream is ignored" a_missing_upstream_is_ignored;
        case "request on a detached head fails" request_on_a_detached_head_fails;
        case "request with a missing base fails"
          request_with_a_missing_base_fails;
        case "request of another branch" request_of_another_branch;
        case "request of another branch on a detached head"
          request_of_another_branch_on_a_detached_head;
        case "request of a missing branch fails"
          request_of_a_missing_branch_fails;
        case "unknown review fails" unknown_review_fails;
      ] );
    ( "drafts",
      [
        case "drafts are hidden until submitted"
          drafts_are_hidden_until_submitted;
        case "entries apply in order" entries_apply_in_order;
        case "comments follow publish order" comments_follow_publish_order;
        case "a batch says what it did" a_batch_says_what_it_did;
        case "watch prints each thing a batch did"
          watch_prints_each_thing_a_batch_did;
        case "watch --once waits for what passes its filter"
          watch_once_waits_for_what_passes_its_filter;
        case "an event its filter fails on isn't skipped"
          an_event_its_filter_fails_on_isnt_skipped;
        case "watch skips a batch that did nothing"
          watch_skips_a_batch_that_did_nothing;
        case "own events are not reported" own_events_are_not_reported;
        case "nothing to submit fails" nothing_to_submit_fails;
        case "a body alone can be submitted" a_body_alone_can_be_submitted;
        case "a review comment leaves the draft"
          a_review_comment_leaves_the_draft;
        case "a review comment is not a batch" a_review_comment_is_not_a_batch;
        case "a review comment keeps an approval"
          a_review_comment_keeps_an_approval;
        case "a review comment on a closed review fails"
          a_review_comment_on_a_closed_review_fails;
        case "discarding an entry" discarding_an_entry;
        case "discarding an unknown entry fails"
          discarding_an_unknown_entry_fails;
        case "discarding someone else's entry fails"
          discarding_someone_elses_entry_fails;
        case "replying to an unknown thread fails"
          replying_to_an_unknown_thread_fails;
        case "replying to a drafted thread fails"
          replying_to_a_drafted_thread_fails;
        case "editing replaces the text of an entry"
          editing_replaces_the_text_of_an_entry;
        case "editing someone else's entry fails"
          editing_someone_elses_entry_fails;
        case "editing a submitted entry fails" editing_a_submitted_entry_fails;
        case "editing on a closed review fails" editing_on_a_closed_review_fails;
      ] );
    ( "viewed files",
      [
        case "a mark keeps the blobs given" a_mark_keeps_the_blobs_given;
        case "marks are each viewer's own" marks_are_each_viewers_own;
        case "unmarking a file" unmarking_a_file;
        case "marking again replaces the blobs" marking_again_replaces_the_blobs;
        case "added and deleted files keep one blob"
          added_and_deleted_files_keep_one_blob;
        case "a stored mark with neither blob fails to read"
          a_stored_mark_with_neither_blob_fails_to_read;
        case "marking in an unknown review fails"
          marking_in_an_unknown_review_fails;
      ] );
    ( "lines",
      [
        case "backwards range fails" backwards_range_fails;
        case "lines past the end fail" lines_past_the_end_fail;
        case "old side has the base file" old_side_has_the_base_file;
        case "missing path fails" missing_path_fails;
        case "a drafted thread keeps its snapshot"
          a_drafted_thread_keeps_its_snapshot;
        case "a thread survives its commits being pruned"
          a_thread_survives_its_commits_being_pruned;
        case "a thread follows its lines down" a_thread_follows_its_lines_down;
        case "a change to its lines modifies a thread"
          a_change_to_its_lines_modifies_a_thread;
        case "deleting its lines outdates a thread"
          deleting_its_lines_outdates_a_thread;
        case "a change elsewhere in the file keeps a thread"
          a_change_elsewhere_in_the_file_keeps_a_thread;
        case "a thread follows its file through a rename"
          a_thread_follows_its_file_through_a_rename;
        case "a deleted file outdates its threads"
          a_deleted_file_outdates_its_threads;
        case "a drafted thread follows its lines"
          a_drafted_thread_follows_its_lines;
        case "a deleted file outdates drafted threads"
          a_deleted_file_outdates_drafted_threads;
        case "editing an entry keeps where it is"
          editing_an_entry_keeps_where_it_is;
      ] );
    ( "roles and states",
      [
        case "only reviewers approve" only_reviewers_approve;
        case "only the author addresses" only_the_author_addresses;
        case "only reviewers resolve" only_reviewers_resolve;
        case "the author edits the description" the_author_edits_the_description;
        case "only the author edits the description"
          only_the_author_edits_the_description;
        case "editing a closed review's description fails"
          editing_a_closed_reviews_description_fails;
        case "editing a missing review fails" editing_a_missing_review_fails;
        case "the author closes" the_author_closes;
        case "a reviewer closes" a_reviewer_closes;
        case "an approved review closes" an_approved_review_closes;
        case "a comment keeps the latest verdict"
          a_comment_keeps_the_latest_verdict;
        case "closing releases the branch" closing_releases_the_branch;
        case "closing twice fails" closing_twice_fails;
        case "closing records who and when" closing_records_who_and_when;
        case "the closed event says who" the_closed_event_says_who;
        case "closers come from closed events" closers_come_from_closed_events;
        case "a closed state needs a closer" a_closed_state_needs_a_closer;
        case "an open state has no closer" an_open_state_has_no_closer;
        case "closing a missing review fails" closing_a_missing_review_fails;
        case "reopening an open thread changes nothing"
          reopening_an_open_thread_changes_nothing;
        case "addressing twice in a draft changes nothing"
          addressing_twice_in_a_draft_changes_nothing;
        case "addressing a resolved thread fails"
          addressing_a_resolved_thread_fails;
        case "a draft can move a thread twice" a_draft_can_move_a_thread_twice;
        case "a closed review takes nothing" a_closed_review_takes_nothing;
        case "a review closed before submit rejects the draft"
          a_review_closed_before_submit_rejects_the_draft;
        case "the review loop" the_review_loop;
        case "threads on unchanged files stay current"
          threads_on_unchanged_files_stay_current;
        case "watch once returns waiting events"
          watch_once_returns_waiting_events;
        case "watch repeats an event that was not printed"
          watch_repeats_an_event_that_was_not_printed;
      ] );
    ( "submitting after someone else acted",
      [
        case "an overtaken state change conflicts"
          an_overtaken_state_change_conflicts;
        case "a change already made counts as applied"
          a_change_already_made_counts_as_applied;
        case "a change still valid after another applies"
          a_change_still_valid_after_another_applies;
      ] );
    ("json", [ case "json shape" json_shape ]);
    ( "valid transitions",
      [
        case "a thread offers each role its transitions"
          a_thread_offers_each_role_its_transitions;
        case "a closed review offers no transitions"
          a_closed_review_offers_no_transitions;
        case "each role has its verdicts" each_role_has_its_verdicts;
        case "both roles may close until it is closed"
          both_roles_may_close_until_it_is_closed;
      ] );
  ]
