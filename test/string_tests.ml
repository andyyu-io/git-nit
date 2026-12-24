open Fixtures

let check name expected ~prefix s =
  Alcotest.(check (option string)) name expected (String.strip_prefix ~prefix s)

let a_prefix_is_stripped () =
  check "once" (Some "a-b") ~prefix:"-" "-a-b";
  check "the whole string" (Some "") ~prefix:"ab" "ab";
  check "empty" (Some "ab") ~prefix:"" "ab"

let another_prefix_is_none () =
  check "absent" None ~prefix:"b" "ab";
  check "longer than the string" None ~prefix:"abc" "ab"

let lines_are_split () =
  let check name expected s =
    Alcotest.(check (list string)) name expected (String.lines s)
  in
  check "empty" [] "";
  check "one, ended" [ "a" ] "a\n";
  check "the last not ended" [ "a"; "b" ] "a\nb";
  check "empty lines are kept" [ ""; "a"; "" ] "\na\n\n"

let tests =
  [
    case "a prefix is stripped" a_prefix_is_stripped;
    case "another prefix is none" another_prefix_is_none;
    case "lines are split" lines_are_split;
  ]
