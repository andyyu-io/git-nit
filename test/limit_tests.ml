open Fixtures

let limit = Mtime.Span.(50 * ms)
let a_fast_test_passes () = within limit ignore

let a_slow_test_fails_with_its_time () =
  match within limit (fun () -> Unix.sleepf 0.1) with
  | () -> Alcotest.fail "expected the test to be too slow"
  | exception (Too_slow { took; limit = _ } as e) ->
      Alcotest.(check bool)
        "its time" true
        (Mtime.Span.is_longer took ~than:limit);
      let said = Printexc.to_string e in
      if not (Str_contains.contains said "over the limit of 50ms") then
        Alcotest.failf "expected the limit in %s" said

let a_slow_failure_is_kept () =
  match
    within limit (fun () ->
        Unix.sleepf 0.1;
        raise Exit)
  with
  | () -> Alcotest.fail "expected the failure"
  | exception Exit -> ()

let tests =
  [
    case "a fast test passes" a_fast_test_passes;
    case "a slow test fails with its time" a_slow_test_fails_with_its_time;
    case "a slow test's own failure is kept" a_slow_failure_is_kept;
  ]
