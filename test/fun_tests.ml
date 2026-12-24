open Fixtures

let a_result_is_remembered () =
  let asked = ref [] in
  let double =
    Fun.memo (module Int) @@ fun n ->
    asked := n :: !asked;
    2 * n
  in
  Alcotest.(check (list int))
    "results" [ 2; 4; 2 ]
    (List.map double [ 1; 2; 1 ]);
  Alcotest.(check (list int)) "asked" [ 1; 2 ] (List.rev !asked)

let a_failure_is_not_remembered () =
  let runs = ref 0 in
  let fails_once =
    Fun.memo (module Int) @@ fun n ->
    incr runs;
    if !runs = 1 then failwith "broken" else n
  in
  Alcotest.check_raises "first" (Failure "broken") (fun () ->
      ignore (fails_once 1 : int));
  Alcotest.(check int) "second" 1 (fails_once 1)

let keys_are_equal_as_their_module_says () =
  let module Caseless = struct
    type t = string

    let equal a b =
      String.equal (String.lowercase_ascii a) (String.lowercase_ascii b)

    let hash s = String.hash (String.lowercase_ascii s)
  end in
  let first = Fun.memo (module Caseless) Fun.id in
  Alcotest.(check (list string))
    "the first of each" [ "a"; "a"; "b" ]
    (List.map first [ "a"; "A"; "b" ])

let tests =
  [
    case "a result is remembered" a_result_is_remembered;
    case "a failure is not remembered" a_failure_is_not_remembered;
    case "keys are equal as their module says"
      keys_are_equal_as_their_module_says;
  ]
