open Model
open Review
open Types

let lines = Fixtures.lines

let hunk old_start old_count new_start new_count : Hunk_span.t =
  { old_start; old_count; new_start; new_count }

let follow hunks r =
  match Line_map.follow hunks r with
  | Unchanged m -> Format.asprintf "%a" Line_range.pp m
  | Modified m -> Format.asprintf "modified %a" Line_range.pp m
  | Deleted -> "deleted"

let check name want hunks r = Alcotest.(check string) name want (follow hunks r)
let no_hunks_keep_the_lines () = check "same" "5-6" [] (lines 5 6)

let lines_added_above_move_them_down () =
  check "two added after line 1" "7-8" [ hunk 1 0 2 2 ] (lines 5 6);
  check "three replaced by one" "3-4" [ hunk 1 3 1 1 ] (lines 5 6)

let lines_added_at_the_top_move_them_down () =
  check "added before line 1" "6-7" [ hunk 0 0 1 1 ] (lines 5 6)

let changes_below_leave_them () =
  check "below" "5-6" [ hunk 9 2 9 0 ] (lines 5 6);
  check "added right after the last" "5-6" [ hunk 6 0 7 1 ] (lines 5 6)

let changed_lines_are_modified () =
  check "first line changed" "modified 5-6" [ hunk 5 1 5 1 ] (lines 5 6);
  check "all replaced by more" "modified 5-9" [ hunk 5 2 5 5 ] (lines 5 6);
  check "one became three" "modified 10-14" [ hunk 11 1 11 3 ] (lines 10 12);
  check "and lines added above" "modified 7-8"
    [ hunk 1 0 2 2; hunk 5 1 7 1 ]
    (lines 5 6)

let a_line_added_between_them_modifies_them () =
  check "between" "modified 5-7" [ hunk 5 0 6 1 ] (lines 5 6)

let deleting_some_leaves_the_rest () =
  check "last" "modified 5-5" [ hunk 6 1 5 0 ] (lines 5 6);
  check "first" "modified 5-5" [ hunk 5 1 4 0 ] (lines 5 6);
  check "middle" "modified 5-6" [ hunk 6 1 5 0 ] (lines 5 7);
  check "both ends" "modified 4-4" [ hunk 4 2 3 0; hunk 7 2 4 0 ] (lines 5 7)

let deleting_them_all_loses_them () =
  check "exactly them" "deleted" [ hunk 5 2 4 0 ] (lines 5 6);
  check "and those around them" "deleted" [ hunk 4 4 3 0 ] (lines 5 6);
  check "the whole file" "deleted" [ hunk 1 6 0 0 ] (lines 5 6)

let a_larger_rewrite_keeps_how_far_in_they_were () =
  check "cut off at its end" "modified 10-11" [ hunk 8 10 8 4 ] (lines 10 12);
  check "past its end" "modified 11-11" [ hunk 8 10 8 4 ] (lines 14 16);
  check "ending with it" "modified 10-14" [ hunk 8 5 8 7 ] (lines 10 12);
  check "running out of it" "modified 4-5" [ hunk 4 2 4 1 ] (lines 5 6)

let hunks_above_add_up () =
  check "two hunks" "4-5" [ hunk 1 0 2 1; hunk 2 2 3 0 ] (lines 5 6)

let tests =
  let case = Fixtures.case in
  [
    case "no hunks keep the lines" no_hunks_keep_the_lines;
    case "lines added above move them down" lines_added_above_move_them_down;
    case "lines added at the top move them down"
      lines_added_at_the_top_move_them_down;
    case "changes below leave them" changes_below_leave_them;
    case "changed lines are modified" changed_lines_are_modified;
    case "a line added between them modifies them"
      a_line_added_between_them_modifies_them;
    case "deleting some leaves the rest" deleting_some_leaves_the_rest;
    case "deleting them all loses them" deleting_them_all_loses_them;
    case "a larger rewrite keeps how far in they were"
      a_larger_rewrite_keeps_how_far_in_they_were;
    case "hunks above add up" hunks_above_add_up;
  ]
