open Model
open Review
open Types
open Fixtures

let themes ?global dir = with_config ?global dir Settings.themes

(* A theme git-nit comes with, with some of its colours changed. *)
let theme ?(changes = []) name : theme =
  let theme = List.assoc (Theme_name.of_string name) Themes.builtin in
  let change colours (name, colour) =
    Theme_colour.set
      (Theme_colour.of_string name |> Option.get)
      (Colour.wrap colour) colours
  in
  { theme with colours = List.fold ~init:theme.colours change changes }

let check_themes light dark (t : themes) =
  let check name expected actual =
    Alcotest.(check string)
      name
      (Api_j.string_of_theme expected)
      (Api_j.string_of_theme actual)
  in
  check "light" light t.light;
  check "dark" dark t.dark

let github_is_the_default () =
  with_repo (fun dir ->
      check_themes (theme "github-light") (theme "github-dark") (themes dir))

let git_config_sets_each () =
  with_repo @@ fun dir ->
  local dir {|[nit "theme"]
	light = solarized-light
	dark = solarized-dark
|};
  check_themes (theme "solarized-light") (theme "solarized-dark") (themes dir)

let one_can_be_set_alone () =
  with_repo @@ fun dir ->
  local dir {|[nit "theme"]
	light = solarized-dark
|};
  check_themes (theme "solarized-dark") (theme "github-dark") (themes dir)

let the_repository_overrides_global_config () =
  with_repo @@ fun dir ->
  local dir {|[nit "theme"]
	light = github-light
|};
  check_themes (theme "github-light") (theme "solarized-dark")
    (themes dir
       ~global:
         {|[nit "theme"]
	light = solarized-light
	dark = solarized-dark
|})

let expect_error text check =
  with_repo @@ fun dir ->
  local dir text;
  match themes dir with
  | _ -> Alcotest.fail "expected an error"
  | exception Error.Error e -> check e

let check_message expected e =
  Alcotest.(check string) "message" expected (Error.message e)

let an_unknown_theme_fails () =
  expect_error {|[nit "theme"]
	dark = solarised
|} @@ function
  | Unknown_theme { appearance = `Dark; value = Some "solarised"; _ } as e ->
      check_message
        "git config's `nit.theme.dark` is `solarised`, which isn't a theme; \
         the themes are `github-dark`, `github-light`, `solarized-dark`, \
         `solarized-light`"
        e
  | e -> Alcotest.failf "got %s" (Error.kind e)

let a_setting_without_a_value_fails () =
  expect_error {|[nit "theme"]
	light
|} @@ function
  | Unknown_theme { appearance = `Light; value = None; _ } as e ->
      check_message
        "git config's `nit.theme.light` has no value; the themes are \
         `github-dark`, `github-light`, `solarized-dark`, `solarized-light`"
        e
  | e -> Alcotest.failf "got %s" (Error.kind e)

let an_unknown_setting_fails () =
  expect_error {|[nit "theme"]
	drak = solarized-dark
|} @@ function
  | Unknown_theme_setting "drak" as e ->
      check_message
        "git config sets `nit.theme.drak`, but the settings are \
         `nit.theme.light`, `nit.theme.dark`, and those of a theme of your \
         own, `nit.theme.<name>.<setting>`"
        e
  | e -> Alcotest.failf "got %s" (Error.kind e)

let a_custom_theme_overrides_its_base () =
  with_repo @@ fun dir ->
  local dir
    {|[nit "theme"]
	dark = mine
[nit "theme.mine"]
	syntax-keyword = "#bb9af7"
	base = solarized-dark
	background = "#123"
	accent = "#7AA2F780"
|};
  check_themes (theme "github-light")
    (theme "solarized-dark"
       ~changes:
         [
           ("background", "#123");
           ("accent", "#7AA2F780");
           ("syntax-keyword", "#bb9af7");
         ])
    (themes dir)

let a_custom_theme_may_have_dots_and_capitals () =
  with_repo @@ fun dir ->
  local dir
    {|[nit "theme"]
	light = Mine.v2
[nit "theme.Mine.v2"]
	base = github-light
	text = "#000000"
|};
  check_themes
    (theme "github-light" ~changes:[ ("text", "#000000") ])
    (theme "github-dark") (themes dir)

let the_repository_overrides_one_colour () =
  with_repo @@ fun dir ->
  local dir {|[nit "theme.mine"]
	text = "#222222"
|};
  check_themes (theme "github-light")
    (theme "github-dark"
       ~changes:[ ("text", "#222222"); ("border", "#333333") ])
    (themes dir
       ~global:
         {|[nit "theme"]
	dark = mine
[nit "theme.mine"]
	base = github-dark
	text = "#111111"
	border = "#333333"
|})

let expect_message text expected = expect_error text (check_message expected)

let an_unknown_theme_lists_your_own () =
  expect_message
    {|[nit "theme"]
	dark = mien
[nit "theme.mine"]
	base = github-dark
|}
    "git config's `nit.theme.dark` is `mien`, which isn't a theme; the themes \
     are `github-dark`, `github-light`, `solarized-dark`, `solarized-light`, \
     `mine`"

let an_unknown_colour_fails () =
  expect_error {|[nit "theme.mine"]
	base = github-dark
	txet = "#111111"
|}
  @@ function
  | Unknown_theme_variable (theme, "txet") as e ->
      Alcotest.(check string) "theme" "mine" (Theme_name.to_string theme);
      let expected =
        "git config sets `nit.theme.mine.txet`, but a theme has no `txet`; it \
         has `base`, `text`, `text-muted`, "
      in
      Alcotest.(check bool)
        "message" true
        (String.starts_with ~prefix:expected (Error.message e))
  | e -> Alcotest.failf "got %s" (Error.kind e)

let without_a_base_a_theme_changes_the_default () =
  with_repo @@ fun dir ->
  local dir
    {|[nit "theme"]
	light = mine
	dark = mine
[nit "theme.mine"]
	accent = "#111111"
|};
  let changes = [ ("accent", "#111111") ] in
  check_themes
    (theme "github-light" ~changes)
    (theme "github-dark" ~changes)
    (themes dir)

let a_base_is_a_builtin_theme () =
  expect_message
    {|[nit "theme.mine"]
	base = other
[nit "theme.other"]
	base = github-dark
|}
    "git config's `nit.theme.mine.base` is `other`, which isn't a theme \
     git-nit comes with; a base is one of `github-dark`, `github-light`, \
     `solarized-dark`, `solarized-light`"

let how_to_write_a_colour =
  "write one as `#rgb`, `#rrggbb` or `#rrggbbaa`, in double quotes in the \
   file, where `#` otherwise starts a comment"

let a_value_that_is_no_colour_fails () =
  [ "red"; "123456"; "#12"; "#12345"; "#12345g"; "#123;x" ]
  |> List.iter @@ fun value ->
     expect_message
       (Format.asprintf {|[nit "theme.mine"]
	base = github-dark
	text = "%s"
|}
          value)
       (Format.asprintf
          "git config's `nit.theme.mine.text` is `%s`, which isn't a colour; %s"
          value how_to_write_a_colour)

let an_unquoted_colour_fails () =
  expect_message {|[nit "theme.mine"]
	base = github-dark
	text = #111111
|}
    (Format.asprintf "git config's `nit.theme.mine.text` has no value; %s"
       how_to_write_a_colour)

let a_builtin_theme_cannot_be_changed () =
  expect_message
    {|[nit "theme.github-dark"]
	base = github-dark
	text = "#111111"
|}
    "git config changes the theme `github-dark`, which git-nit comes with; \
     give yours another name, with `github-dark` as its `base`"

let tests =
  [
    case "GitHub's is the default" github_is_the_default;
    case "git config sets each" git_config_sets_each;
    case "one can be set alone" one_can_be_set_alone;
    case "the repository overrides global config"
      the_repository_overrides_global_config;
    case "an unknown theme fails" an_unknown_theme_fails;
    case "a setting without a value fails" a_setting_without_a_value_fails;
    case "an unknown setting fails" an_unknown_setting_fails;
    case "a custom theme overrides its base" a_custom_theme_overrides_its_base;
    case "a custom theme's name may have dots and capitals"
      a_custom_theme_may_have_dots_and_capitals;
    case "the repository overrides one colour"
      the_repository_overrides_one_colour;
    case "an unknown theme lists your own" an_unknown_theme_lists_your_own;
    case "an unknown colour fails" an_unknown_colour_fails;
    case "without a base, a theme changes the default"
      without_a_base_a_theme_changes_the_default;
    case "a base is a built-in theme" a_base_is_a_builtin_theme;
    case "a value that is no colour fails" a_value_that_is_no_colour_fails;
    case "an unquoted colour fails" an_unquoted_colour_fails;
    case "a built-in theme can't be changed" a_builtin_theme_cannot_be_changed;
  ]
