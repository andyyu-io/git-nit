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

let tests =
  [
    case "a prefix is stripped" a_prefix_is_stripped;
    case "another prefix is none" another_prefix_is_none;
  ]
