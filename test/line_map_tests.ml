open Model
open Review
open Types

let hunk old_start old_count new_start new_count : Hunk_span.t =
  { old_start; old_count; new_start; new_count }

let lines first last : Line_range.t = { first; last }

let follow hunks r =
  match Line_map.follow hunks r with
  | Some (m : Line_range.t) -> Format.asprintf "%d-%d" m.first m.last
  | None -> "gone"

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

let a_change_to_the_lines_loses_them () =
  check "first line changed" "gone" [ hunk 5 1 5 1 ] (lines 5 6);
  check "last line deleted" "gone" [ hunk 6 1 5 0 ] (lines 5 6);
  check "a hunk across them" "gone" [ hunk 4 4 4 1 ] (lines 5 6)

let a_line_added_between_them_loses_them () =
  check "between" "gone" [ hunk 5 0 6 1 ] (lines 5 6)

let hunks_above_add_up () =
  check "two hunks" "4-5" [ hunk 1 0 2 1; hunk 2 2 3 0 ] (lines 5 6)

let tests =
  let case name f = Alcotest.test_case name `Quick f in
  [
    case "no hunks keep the lines" no_hunks_keep_the_lines;
    case "lines added above move them down" lines_added_above_move_them_down;
    case "lines added at the top move them down"
      lines_added_at_the_top_move_them_down;
    case "changes below leave them" changes_below_leave_them;
    case "a change to the lines loses them" a_change_to_the_lines_loses_them;
    case "a line added between them loses them"
      a_line_added_between_them_loses_them;
    case "hunks above add up" hunks_above_add_up;
  ]
