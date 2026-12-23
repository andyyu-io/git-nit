open Model.Types
open Navigation
open Fixtures

let check name expected ~uses files =
  Alcotest.(check (list string))
    name expected
    (List.map Path.to_string
       (Reading_order.sort
          ~uses:
            (List.map
               (fun (user, used) : Reading_order.use ->
                 { user = Path.of_string user; used = Path.of_string used })
               uses)
          (List.map Path.of_string files)))

let without_uses_it_is_by_path () =
  check "by path"
    [ "a.ml"; "a/x.ml"; "b.ml" ]
    ~uses:[]
    [ "b.ml"; "a/x.ml"; "a.ml" ]

let what_is_used_comes_just_before () =
  check "a chain, then the rest" [ "c"; "b"; "a"; "d" ]
    ~uses:[ ("a", "b"); ("b", "c") ]
    [ "a"; "b"; "c"; "d" ]

let a_test_follows_what_it_tests () =
  check "the test second"
    [ "a.ts"; "a.test.ts"; "b.ts" ]
    ~uses:[ ("a.test.ts", "a.ts") ]
    [ "a.test.ts"; "a.ts"; "b.ts" ]

let a_file_used_twice_is_read_once () =
  check "before both" [ "z"; "a"; "b" ]
    ~uses:[ ("a", "z"); ("b", "z") ]
    [ "a"; "b"; "z" ]

let directories_stay_together () =
  check "lib before bin, and in order inside"
    [ "lib/z.ml"; "lib/a.ml"; "bin/main.ml"; "bin/other.ml" ]
    ~uses:[ ("bin/main.ml", "lib/a.ml"); ("lib/a.ml", "lib/z.ml") ]
    [ "bin/main.ml"; "bin/other.ml"; "lib/a.ml"; "lib/z.ml" ]

let nested_directories_are_ordered () =
  check "the same rule at each level"
    [ "lib/z/a.ml"; "lib/b/a.ml"; "lib/b/c.ml" ]
    ~uses:[ ("lib/b/c.ml", "lib/z/a.ml") ]
    [ "lib/b/a.ml"; "lib/b/c.ml"; "lib/z/a.ml" ]

let files_that_use_each_other_are_each_read_once () =
  check "what the cycle uses is still first" [ "d"; "c"; "b"; "a" ]
    ~uses:[ ("a", "b"); ("b", "c"); ("c", "b"); ("c", "d") ]
    [ "a"; "b"; "c"; "d" ]

let directories_that_use_each_other_stay_together () =
  check "the first comes last"
    [ "b/x"; "b/y"; "a/x"; "a/y" ]
    ~uses:[ ("a/x", "b/x"); ("b/y", "a/y") ]
    [ "a/x"; "a/y"; "b/x"; "b/y" ]

let a_file_and_a_directory_of_one_name () =
  check "both are kept" [ "a/x"; "a" ] ~uses:[ ("a", "a/x") ] [ "a"; "a/x" ]

let unchanged_files_are_left_out () =
  check "only the files given" [ "a"; "c" ]
    ~uses:[ ("a", "b"); ("b", "c") ]
    [ "a"; "c" ]

let files_of_one_name_stay_together () =
  check "without a use between them"
    [ "b.ml"; "b.mli"; "a.ml"; "a.mli" ]
    ~uses:[ ("a.ml", "b.mli") ]
    [ "a.ml"; "a.mli"; "b.ml"; "b.mli" ];
  check "what uses one of them comes after all"
    [ "z.ts"; "z.test.ts"; "a.ts" ]
    ~uses:[ ("a.ts", "z.ts"); ("z.test.ts", "z.ts") ]
    [ "a.ts"; "z.test.ts"; "z.ts" ]

let a_first_dot_is_part_of_the_name () =
  check "dotfiles are apart" [ ".b"; ".a"; ".c" ]
    ~uses:[ (".a", ".b") ]
    [ ".a"; ".b"; ".c" ]

let a_directory_is_not_of_a_file's_name () =
  check "each file once"
    [ "a.d/x"; "a.ml"; "a.mli" ]
    ~uses:[ ("a.ml", "a.d/x") ]
    [ "a.d/x"; "a.ml"; "a.mli" ]

let tests =
  [
    case "without uses it is by path" without_uses_it_is_by_path;
    case "what is used comes just before" what_is_used_comes_just_before;
    case "a test follows what it tests" a_test_follows_what_it_tests;
    case "a file used twice is read once" a_file_used_twice_is_read_once;
    case "directories stay together" directories_stay_together;
    case "nested directories are ordered" nested_directories_are_ordered;
    case "files that use each other are each read once"
      files_that_use_each_other_are_each_read_once;
    case "directories that use each other stay together"
      directories_that_use_each_other_stay_together;
    case "a file and a directory of one name" a_file_and_a_directory_of_one_name;
    case "files of one name stay together" files_of_one_name_stay_together;
    case "a first dot is part of the name" a_first_dot_is_part_of_the_name;
    case "a directory is not of a file's name"
      a_directory_is_not_of_a_file's_name;
    case "unchanged files are left out" unchanged_files_are_left_out;
  ]
