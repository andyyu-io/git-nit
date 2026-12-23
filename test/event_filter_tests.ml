open Model
open Types
open Review

let string = Alcotest.string
let andy : author = { name = Author.of_string "Andy Yu"; kind = `Person }
let review = Review_id.of_int 1
let batch = Batch_no.of_int 1
let at = Time.now ()
let verdict : verdict_event = { review; batch; author = andy; at }

let thread : thread =
  {
    review;
    n = Thread_no.of_int 1;
    patchset = Patchset_no.of_int 1;
    path = Path.of_string "a.txt";
    side = `New;
    line_start = 1;
    line_end = 1;
    quoted = "one";
    created_by = andy;
    created_at = at;
    anchor = `Outdated;
    state = `Open;
    valid_transitions = [];
    addressed_in = None;
    comments = [];
  }

let moved : thread_event = { review; batch; author = andy; at; thread }

let events : watch_event list =
  [
    `Patchset
      {
        review;
        patchset =
          {
            n = Patchset_no.of_int 1;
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
    `Note { review; batch; author = andy; at; body = "Thanks" };
    `Approved verdict;
    `Changes_requested verdict;
    `Closed { review; author = andy; at };
  ]

let kind_in_json event =
  Yojson.Safe.from_string (Api_j.string_of_watch_event event)
  |> Yojson.Safe.Util.member "kind"
  |> Yojson.Safe.Util.to_string

let all = List.map kind_in_json events

let parsed text =
  match Event_filter.parse text with
  | Ok filter -> filter
  | Error p -> Alcotest.failf "%s: %a" text Event_filter.pp_problem p

let passing filter =
  List.filter (Event_filter.passes filter) events |> List.map kind_in_json

let check text expected =
  Alcotest.(check (list string)) text expected (passing (parsed text))

let without left_out =
  List.filter (fun kind -> not (List.mem kind left_out)) all

let everything_passes_no_filter () =
  Alcotest.(check (list string)) "all" all (passing Event_filter.everything)

let each_kind_is_named_as_in_json () =
  List.iter (fun kind -> check (Format.asprintf "kind=%s" kind) [ kind ]) all

let the_operators () =
  check "kind=comment" [ "comment" ];
  check "kind==comment" [ "comment" ];
  check "kind!=resolved" (without [ "resolved" ]);
  check "kind in (comment, reopened)" [ "comment"; "reopened" ];
  check "kind notin (resolved,addressed)" (without [ "resolved"; "addressed" ])

let spaces_dont_matter () =
  check "  kind  =  comment  " [ "comment" ];
  check "kind in(comment,note)" [ "comment"; "note" ];
  check "kind notin ( resolved ) , kind != note"
    (without [ "resolved"; "note" ])

let every_requirement_must_be_met () =
  check "kind in (comment, note), author.name=Andy Yu" [ "comment"; "note" ];
  check "kind in (comment, note), author.name=bot" [];
  check "kind!=note,kind=note" []

let a_patchset_has_no_author () =
  check "author.name=Andy Yu" (without [ "patchset" ]);
  check "author.name!=Andy Yu" [ "patchset" ];
  check "author.name notin (Andy Yu, bot)" [ "patchset" ]

let printing_reads_back () =
  let text = "kind notin (resolved, note), author.name in (Andy Yu)" in
  Alcotest.check string "printed" text
    (Format.asprintf "%a" Event_filter.pp (parsed text))

let refused text message =
  match Event_filter.parse text with
  | Ok _ -> Alcotest.failf "expected %S to be refused" text
  | Error p ->
      Alcotest.check string text message
        (Format.asprintf "%a" Event_filter.pp_problem p)

let mistakes_are_refused () =
  refused "path=a.txt"
    "`path` isn't a key to filter by: use `kind`, `author.name`";
  refused "kind=comments"
    "`comments` isn't a kind of event: use `patchset`, `comment`, `addressed`, \
     `resolved`, `reopened`, `note`, `approved`, `changes_requested`, `closed`";
  refused "kind notin (resolved, nope)"
    "`nope` isn't a kind of event: use `patchset`, `comment`, `addressed`, \
     `resolved`, `reopened`, `note`, `approved`, `changes_requested`, `closed`";
  refused "kind" "`kind` needs one of `=`, `!=`, `in`, `notin` after its key";
  refused "kind=resolved, " "a requirement, such as `kind=comment`, is missing";
  refused "" "a requirement, such as `kind=comment`, is missing";
  List.iter
    (fun text ->
      refused text
        "`kind` needs a value, or a list in parentheses after `in` or `notin`")
    [ "kind="; "kind in comment"; "kind in ()"; "kind in (note,)" ];
  refused "kind in (note" "the list for `kind` doesn't end with `)`";
  refused "kind=(note)" "`(note)` can't have `(` in it"

let tests =
  let case = Fixtures.case in
  [
    case "everything passes no filter" everything_passes_no_filter;
    case "each kind is named as in JSON" each_kind_is_named_as_in_json;
    case "the operators" the_operators;
    case "spaces don't matter" spaces_dont_matter;
    case "every requirement must be met" every_requirement_must_be_met;
    case "a patchset has no author" a_patchset_has_no_author;
    case "printing reads back" printing_reads_back;
    case "mistakes are refused" mistakes_are_refused;
  ]
