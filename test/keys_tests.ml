open Git_nit
open Types
open Fixtures

(* Run [f] with git's global config in a file of its own holding [global], so
   the tests never read the real one. *)
let with_global ?(global = "") f =
  let file = Filename.temp_file "git-nit-global" ".gitconfig" in
  write (Filename.dirname file) (Filename.basename file) global;
  let before = Sys.getenv_opt "GIT_CONFIG_GLOBAL" in
  Unix.putenv "GIT_CONFIG_GLOBAL" file;
  Fun.protect
    ~finally:(fun () ->
      Unix.putenv "GIT_CONFIG_GLOBAL" (Option.value before ~default:"/dev/null");
      Sys.remove file)
    f

let keymap ?global dir =
  with_global ?global (fun () ->
      Eio_main.run (fun stdenv ->
          Core.with_env stdenv ~last_migration:Frozen ~dir
            ~actor:(Named { name = Author.of_string "you"; kind = `Person })
            Core.keymap))

(* Append text to the repository's own config. *)
let local dir text =
  let path = Filename.concat dir ".git/config" in
  let before = In_channel.with_open_text path In_channel.input_all in
  Out_channel.with_open_text path (fun oc ->
      output_string oc before;
      output_string oc text)

let shown (k : keymap) =
  List.map
    (fun (b : key_binding) ->
      Format.asprintf "%a=%a" Key_action.pp b.action Key.pp b.key)
    k.bindings

let strings = Alcotest.(list string)

let every_action_has_its_default () =
  with_repo (fun dir ->
      Alcotest.check strings "bindings"
        [
          "next-file=j";
          "previous-file=k";
          "next-hunk=n";
          "previous-hunk=p";
          "toggle-file=x";
          "toggle-viewed=v";
          "filter-files=t";
          "conversation-tab=1";
          "commits-tab=2";
          "files-tab=3";
          "help=?";
        ]
        (shown (keymap dir)))

let binding action k =
  match
    List.find_opt
      (fun (b : key_binding) -> Key_action.equal b.action action)
      k.bindings
  with
  | Some b -> Format.asprintf "%a" Key.pp b.key
  | None -> Alcotest.failf "no binding for %a" Key_action.pp action

let git_config_overrides_defaults () =
  with_repo (fun dir ->
      local dir {|[nit "keys"]
	next-file = Ctrl+Shift+Down
	help = H
|};
      let k = keymap dir in
      Alcotest.(check string)
        "next-file" "ctrl+shift+down" (binding `Next_file k);
      Alcotest.(check string) "help" "H" (binding `Help k);
      Alcotest.(check string) "previous-file" "k" (binding `Previous_file k))

let the_repository_overrides_global_config () =
  with_repo (fun dir ->
      local dir {|[nit "keys"]
	next-file = f
|};
      let k =
        keymap dir ~global:{|[nit "keys"]
	next-file = g
	previous-file = b
|}
      in
      Alcotest.(check string) "next-file" "f" (binding `Next_file k);
      Alcotest.(check string) "previous-file" "b" (binding `Previous_file k))

let parsed value =
  match Keys.parse (Some value) with
  | Ok k -> Format.asprintf "%a" Key.pp k
  | Error p ->
      Alcotest.failf "%S: %s" value (Error.message (Invalid_key (`Help, p)))

let keys_are_parsed () =
  List.iter
    (fun (value, expected) ->
      Alcotest.(check string) value expected (parsed value))
    [
      ("j", "j");
      ("J", "J");
      ("?", "?");
      ("+", "+");
      ("ctrl++", "ctrl++");
      ("META+alt+k", "alt+meta+k");
      ("Escape", "escape");
      ("shift+PageDown", "shift+pagedown");
      (" ", "space");
      ("é", "é");
    ]

let expect_key_error ?global ~local:text dir check =
  local dir text;
  match keymap ?global dir with
  | _ -> Alcotest.fail "expected an error"
  | exception Error.Error e ->
      check e;
      Alcotest.(check bool) "message" true (String.length (Error.message e) > 0)

let problem_of = function
  | Error.Invalid_key (`Next_file, p) -> Error.problem_code p
  | e ->
      Alcotest.failf "expected invalid_key on next-file, got %s" (Error.kind e)

let bad_key value expected () =
  with_repo (fun dir ->
      expect_key_error dir
        ~local:(Format.asprintf {|[nit "keys"]
	next-file = %s
|} value)
        (fun e -> Alcotest.(check string) value expected (problem_of e)))

let a_setting_without_a_value_fails () =
  with_repo (fun dir ->
      expect_key_error dir ~local:{|[nit "keys"]
	next-file
|} (fun e ->
          Alcotest.(check string) "problem" "no_key" (problem_of e)))

let an_unknown_action_fails () =
  with_repo (fun dir ->
      expect_key_error dir ~local:{|[nit "keys"]
	next-fiel = f
|} (function
        | Unknown_key_action name ->
            Alcotest.(check string) "name" "next-fiel" name
        | e -> Alcotest.failf "got %s" (Error.kind e)))

let a_bad_global_setting_fails () =
  with_repo (fun dir ->
      expect_key_error dir ~local:"" ~global:{|[nit "keys"]
	help = hyper+h
|}
        (function
        | Invalid_key (`Help, Unknown_modifier m) ->
            Alcotest.(check string) "modifier" "hyper" m
        | e -> Alcotest.failf "got %s" (Error.kind e)))

let a_key_bound_twice_fails () =
  with_repo (fun dir ->
      expect_key_error dir ~local:{|[nit "keys"]
	files-tab = k
|} (function
        | Key_bound_twice (k, first, second) ->
            Alcotest.(check string) "key" "k" (Format.asprintf "%a" Key.pp k);
            Alcotest.(check string)
              "first" "previous-file"
              (Key_action.to_string first);
            Alcotest.(check string)
              "second" "files-tab"
              (Key_action.to_string second)
        | e -> Alcotest.failf "got %s" (Error.kind e)))

let moving_a_default_away_frees_its_key () =
  with_repo (fun dir ->
      local dir {|[nit "keys"]
	next-file = k
	previous-file = K
|};
      let k = keymap dir in
      Alcotest.(check string) "next-file" "k" (binding `Next_file k);
      Alcotest.(check string) "previous-file" "K" (binding `Previous_file k))

let tests =
  let case name f = Alcotest.test_case name `Quick f in
  [
    case "every action has its default" every_action_has_its_default;
    case "git config overrides defaults" git_config_overrides_defaults;
    case "the repository overrides global config"
      the_repository_overrides_global_config;
    case "keys are parsed" keys_are_parsed;
    case "moving a default away frees its key"
      moving_a_default_away_frees_its_key;
    case "a setting without a value fails" a_setting_without_a_value_fails;
    case "an empty key fails" (bad_key {|""|} "no_key");
    case "an unknown modifier fails" (bad_key "super+j" "unknown_modifier");
    case "two characters fail" (bad_key "jj" "unknown_key");
    case "an unknown key name fails" (bad_key "ctrl+F13" "unknown_key");
    case "shift with a character fails"
      (bad_key "shift+j" "shift_with_character");
    case "an unknown action fails" an_unknown_action_fails;
    case "a bad global setting fails" a_bad_global_setting_fails;
    case "a key bound twice fails" a_key_bound_twice_fails;
  ]
