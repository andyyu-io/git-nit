open Fixtures

let all_run_at_once () =
  Eio_main.run @@ fun _ ->
  let started = ref 0 in
  let task result () =
    incr started;
    Eio.Fiber.yield ();
    Alcotest.(check int) "started by then" 3 !started;
    result
  in
  let open Concurrently in
  let+ number = task 1 and+ text = task "a" and+ letter = task 'b' in
  Alcotest.(check int) "the first" 1 number;
  Alcotest.(check string) "the second" "a" text;
  Alcotest.(check char) "the third" 'b' letter

let a_failure_cancels_those_before_it () =
  Eio_main.run @@ fun _ ->
  let finished = ref [] in
  let task name () =
    Eio.Fiber.yield ();
    finished := name :: !finished
  in
  let failing () = failwith "broken" in
  let open Concurrently in
  match
    let+ () = task "before" and+ () = failing and+ () = task "after" in
    ()
  with
  | () -> Alcotest.fail "expected a failure"
  | exception Failure message ->
      Alcotest.(check string) "its error" "broken" message;
      Alcotest.(check (list string)) "finished" [ "after" ] !finished

let tests =
  [
    case "all run at once" all_run_at_once;
    case "a failure cancels those before it" a_failure_cancels_those_before_it;
  ]
