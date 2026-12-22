open Model
open Review
open Types
open Fixtures

let themes ?global dir = with_config ?global dir Core.themes

let check_themes expected (t : themes) =
  Alcotest.(check string)
    "themes" expected
    (Format.asprintf "%a %a" Theme.pp t.light Theme.pp t.dark)

let github_is_the_default () =
  with_repo (fun dir -> check_themes "github-light github-dark" (themes dir))

let git_config_sets_each () =
  with_repo (fun dir ->
      local dir
        {|[nit "theme"]
	light = solarized-light
	dark = solarized-dark
|};
      check_themes "solarized-light solarized-dark" (themes dir))

let one_can_be_set_alone () =
  with_repo (fun dir ->
      local dir {|[nit "theme"]
	light = solarized-dark
|};
      check_themes "solarized-dark github-dark" (themes dir))

let the_repository_overrides_global_config () =
  with_repo (fun dir ->
      local dir {|[nit "theme"]
	light = github-light
|};
      check_themes "github-light solarized-dark"
        (themes dir
           ~global:
             {|[nit "theme"]
	light = solarized-light
	dark = solarized-dark
|}))

let expect_error text check =
  with_repo (fun dir ->
      local dir text;
      match themes dir with
      | _ -> Alcotest.fail "expected an error"
      | exception Error.Error e -> check e)

let check_message expected e =
  Alcotest.(check string) "message" expected (Error.message e)

let an_unknown_theme_fails () =
  expect_error {|[nit "theme"]
	dark = solarised
|} (function
    | Unknown_theme (Dark, Some "solarised") as e ->
        check_message
          "git config's `nit.theme.dark` is `solarised`, which isn't a theme; \
           the themes are `github-light`, `github-dark`, `solarized-light`, \
           `solarized-dark`"
          e
    | e -> Alcotest.failf "got %s" (Error.kind e))

let a_setting_without_a_value_fails () =
  expect_error {|[nit "theme"]
	light
|} (function
    | Unknown_theme (Light, None) as e ->
        check_message
          "git config's `nit.theme.light` has no value; the themes are \
           `github-light`, `github-dark`, `solarized-light`, `solarized-dark`"
          e
    | e -> Alcotest.failf "got %s" (Error.kind e))

let an_unknown_setting_fails () =
  expect_error {|[nit "theme"]
	drak = solarized-dark
|} (function
    | Unknown_theme_setting "drak" as e ->
        check_message
          "git config sets `nit.theme.drak`, but the settings are \
           `nit.theme.light`, `nit.theme.dark`"
          e
    | e -> Alcotest.failf "got %s" (Error.kind e))

let tests =
  let case name f = Alcotest.test_case name `Quick f in
  [
    case "GitHub's is the default" github_is_the_default;
    case "git config sets each" git_config_sets_each;
    case "one can be set alone" one_can_be_set_alone;
    case "the repository overrides global config"
      the_repository_overrides_global_config;
    case "an unknown theme fails" an_unknown_theme_fails;
    case "a setting without a value fails" a_setting_without_a_value_fails;
    case "an unknown setting fails" an_unknown_setting_fails;
  ]
