open Model
open Types
open Review

let string = Alcotest.string
let andy : author = { name = Author.of_string "Andy Yu"; kind = `Person }
let review = Review_id.of_int 1
let batch = Batch_no.of_int 1
let at = Time.now ()
let verdict : verdict_event = { review; batch; author = andy; at }
let thread = Thread_no.of_int 1
let moved : thread_event = { review; batch; author = andy; at; thread }

let events : watch_event list =
  [
    `Snapshot
      {
        review;
        snapshot =
          {
            n = Snapshot_no.of_int 1;
            base_branch = "main";
            base = Oid.of_string (String.make 40 'a');
            head = Oid.of_string (String.make 40 'b');
            seen_at = at;
          };
      };
    `Comment
      {
        review;
        batch;
        author = andy;
        at;
        comment = { id = Comment_id.of_int 1; body = "why?"; suggestion = None };
        thread;
      };
    `Addressed moved;
    `Resolved moved;
    `Reopened moved;
    `Review_comment
      { review; batch = Some batch; author = andy; at; body = "Thanks" };
    `Approved verdict;
    `Changes_requested verdict;
    `Closed { review; outcome = `Merged; author = andy; at };
  ]

let kind_in_json event =
  Yojson.Safe.from_string (Api_j.string_of_watch_event event)
  |> Yojson.Safe.Util.member "kind"
  |> Yojson.Safe.Util.to_string

let all = List.map kind_in_json events

let parsed text =
  match Event_filter.parse text with
  | Ok filter -> filter
  | Error reason -> Alcotest.failf "%s: %s" text reason

let passing filter =
  List.filter (Event_filter.passes filter) events |> List.map kind_in_json

let check text expected =
  Alcotest.(check (list string)) text expected (passing (parsed text))

let without left_out = List.filter (fun kind -> kind <> left_out) all

let everything_passes_no_filter () =
  Alcotest.(check (list string)) "all" all (passing Event_filter.everything)

let events_are_filtered_by_their_json () =
  List.iter
    (fun kind -> check (Format.asprintf {|.kind == "%s"|} kind) [ kind ])
    all;
  check {|.kind != "resolved"|} (without "resolved");
  check {|.kind == "comment" or .kind == "review_comment"|}
    [ "comment"; "review_comment" ];
  check {|.author?.name? == "Andy Yu"|} (without "snapshot");
  check {|.comment?.body? == "why?"|} [ "comment" ];
  check {|select(.kind == "comment")|} [ "comment" ];
  check ".snapshot?" [ "snapshot" ]

let a_filter_prints_as_written () =
  let text = {|.kind != "resolved"|} in
  Alcotest.check string "printed" text
    (Format.asprintf "%a" Event_filter.pp (parsed text))

let contains message expected =
  if not (Str_contains.contains message expected) then
    Alcotest.failf "expected %S in %S" expected message

let bad_syntax_is_refused () =
  match Event_filter.parse ".kind ==" with
  | Ok _ -> Alcotest.fail "expected it to be refused"
  | Error reason -> contains reason "Problem parsing"

let a_missing_field_fails () =
  let filter = parsed {|.author.name == "Andy Yu"|} in
  match Event_filter.passes filter (List.hd events) with
  | _ -> Alcotest.fail "expected a snapshot to have no author"
  | exception Error.Error (Event_filter_failed { filter; reason }) ->
      Alcotest.check string "filter" {|.author.name == "Andy Yu"|} filter;
      contains reason {|field "author"|}

let tests =
  let case = Fixtures.case in
  [
    case "everything passes no filter" everything_passes_no_filter;
    case "events are filtered by their JSON" events_are_filtered_by_their_json;
    case "a filter prints as written" a_filter_prints_as_written;
    case "bad syntax is refused" bad_syntax_is_refused;
    case "a missing field fails" a_missing_field_fails;
  ]
