open Model
open Indexer
open Fixtures

(* Small dune projects, indexed with the real ocamllsp. *)

let library =
  {|let greet name = "hello " ^ name
module First = struct let t = 1 end
module Second = struct let t = 2 end
type point = { x : int; y : int }
let sum { x; y } = x + y
type shape = Round of int
let round = Round 1
|}

let interface =
  {|val greet : string -> string
module First : sig val t : int end
module Second : sig val t : int end
type point = { x : int; y : int }
val sum : point -> int
(** Adds {b both}. *)

type shape = Round of int
val round : shape
|}

let caller =
  {|let greeting = Library.greet "you"
let first = Library.First.t
let second = Library.Second.t
let accented = ("é𝒳", Library.greet greeting)
let shadowed = let a = 1 in let a = a + 1 in a
let total = Library.sum { x = 1; y = 2 }
|}

let write_project dir =
  write dir "dune-project" "(lang dune 3.0)";
  write dir "dune" "(library (name sample) (wrapped false))";
  write dir "library.ml" library;
  write dir "library.mli" interface;
  write dir "caller.ml" caller;
  sh dir "git add -A"

let build dir = sh dir "DUNE_CACHE=disabled dune build --root ."

let with_project f =
  with_repo @@ fun dir ->
  write_project dir;
  f dir

let with_built_project f =
  with_project @@ fun dir ->
  build dir;
  f dir

(* A built project, made once for the tests that only read it. *)
let shared_project =
  lazy
    (let dir = Filename.temp_dir "git-nit-test" "" in
     at_exit (fun () ->
         ignore (Sys.command (Format.asprintf "rm -rf %s" (Filename.quote dir))));
     sh dir "git init -q";
     write_project dir;
     build dir;
     dir)

let reading_built_project f = f (Lazy.force shared_project)

let index ?(server = Lsp_index.ocaml) ?(jobs = 2) ?(on_progress = ignore) dir =
  Eio_main.run @@ fun stdenv ->
  Eio.Switch.run @@ fun sw ->
  let proc = Eio.Stdenv.process_mgr stdenv in
  Lsp_index.index proc ~clock:(Eio.Stdenv.clock stdenv)
    ~fs:(Eio.Stdenv.fs stdenv)
    (Git.discover ~sw proc (Path.of_string dir))
    server ~jobs ~on_progress

let site path line byte : Code_index.site =
  { path = Path.of_string path; position = { line; byte } }

let show ({ path; position = { line; byte } } : Code_index.site) =
  Format.asprintf "%a:%d:%d" Path.pp path line byte

let definitions_of (index : Code_index.t) at =
  List.filter_map
    (fun (r : Code_index.reference) ->
      if Code_index.compare_site r.at at = 0 then Some (show r.definition)
      else None)
    index.references

let check_definition index name at definition =
  Alcotest.(check (list string))
    name
    [ show definition ]
    (definitions_of index at)

let names_resolve_across_files_and_scopes () =
  reading_built_project @@ fun dir ->
  let check = check_definition (index dir) in
  let greet = site "library.ml" 0 4 in
  check "another file's value" (site "caller.ml" 0 23) greet;
  check "a value after non-ASCII text" (site "caller.ml" 3 34) greet;
  check "First.t" (site "caller.ml" 1 26) (site "library.ml" 1 26);
  check "Second.t" (site "caller.ml" 2 28) (site "library.ml" 2 27);
  check "a parameter" (site "library.ml" 0 28) (site "library.ml" 0 10);
  check "a punned field" (site "library.ml" 4 19) (site "library.ml" 4 10);
  check "the outer a" (site "caller.ml" 4 36) (site "caller.ml" 4 19);
  check "the inner a" (site "caller.ml" 4 45) (site "caller.ml" 4 32)

let a_definition_lists_its_references () =
  reading_built_project @@ fun dir ->
  let kind : Code_index.kind -> string = function
    | Use -> "use"
    | Declaration -> "declaration"
  in
  let greet = site "library.ml" 0 4 in
  Alcotest.(check (list string))
    "references to greet"
    [
      "caller.ml:0:23 use"; "caller.ml:3:34 use"; "library.mli:0:4 declaration";
    ]
    (List.filter_map
       (fun (r : Code_index.reference) ->
         if Code_index.compare_site r.definition greet = 0 then
           Some (Format.asprintf "%s %s" (show r.at) (kind r.kind))
         else None)
       (index dir).references)

let definition_name (index : Code_index.t) at =
  match
    List.find_opt
      (fun (d : Code_index.definition) -> Code_index.compare_site d.at at = 0)
      index.definitions
  with
  | Some definition -> definition.name
  | None -> Alcotest.failf "no definition at %s" (show at)

let definitions_have_the_sources_names () =
  reading_built_project @@ fun dir ->
  let index = index dir in
  let check name at expected =
    Alcotest.(check (option string)) name expected (definition_name index at)
  in
  check "a value" (site "library.ml" 0 4) (Some "greet");
  check "a punned field" (site "library.ml" 4 10) (Some "x");
  check "a file's module" (site "library.ml" 0 0) None

let definitions_say_what_they_are () =
  reading_built_project @@ fun dir ->
  let index = index dir in
  let check name at expected =
    let found =
      List.find_opt
        (fun (d : Code_index.definition) -> Code_index.compare_site d.at at = 0)
        index.definitions
    in
    Alcotest.(check (option string))
      name (Some expected)
      (Option.bind found (fun (d : Code_index.definition) -> d.documentation))
  in
  check "a value" (site "library.ml" 0 4) {|```ocaml
string -> string
```|};
  check "documented in the interface" (site "library.ml" 4 4)
    {|```ocaml
point -> int
```
***
Adds **both**.|};
  check "a local" (site "caller.ml" 4 19) {|```ocaml
int
```|};
  check "a constructor, as used" (site "library.ml" 5 13)
    {|```ocaml
int -> shape
```|}

let the_number_of_servers_does_not_change_the_index () =
  reading_built_project @@ fun dir ->
  Alcotest.(check bool) "same" true (index ~jobs:1 dir = index ~jobs:3 dir)

let check_error name expected f =
  match f () with
  | (_ : Code_index.t) -> Alcotest.failf "%s: expected an error" name
  | exception Error.Error e ->
      let fields = json_object (Yojson.Safe.to_string (Error.json e)) in
      Alcotest.(check string) name expected (field "problem" fields);
      Alcotest.(check string)
        name {|"language_server_failed"|} (field "error" fields)

let running command : Lsp_index.server = { Lsp_index.ocaml with command }

(* A server that answers every request with [result]. *)
let answering result =
  let body = Format.asprintf {|{"jsonrpc":"2.0","id":1,"result":%s}|} result in
  running
    [
      "sh";
      "-c";
      Format.asprintf {|printf 'Content-Length: %d\r\n\r\n%%s' '%s'; cat|}
        (String.length body) body;
    ]

let progress_counts_every_file () =
  reading_built_project @@ fun dir ->
  let reported = ref [] in
  let on_progress ({ indexed; total } : Lsp_index.progress) =
    reported := Format.asprintf "%d/%d" indexed total :: !reported
  in
  ignore (index ~on_progress dir);
  Alcotest.(check (list string))
    "reported"
    [ "0/3"; "1/3"; "2/3"; "3/3" ]
    (List.rev !reported)

let a_server_that_fails_says_how () =
  with_project @@ fun dir ->
  let check name expected server =
    check_error name expected (fun () -> index ~server ~jobs:1 dir)
  in
  check "no such program" {|"not_started"|} (running [ "no-such-server" ]);
  check "exits at once" {|"exited"|} (running [ "true" ]);
  check "not the protocol" {|"unexpected_answer"|}
    (running [ "echo"; "Content-Length: none" ]);
  check "not the answer asked for" {|"unexpected_answer"|} (answering "7");
  check "no positions in UTF-8" {|"no_utf8_positions"|}
    (answering {|{"capabilities":{}}|});
  check "no semantic tokens" {|"no_semantic_tokens"|}
    (answering {|{"capabilities":{"positionEncoding":"utf-8"}}|})

let an_unbuilt_project_has_no_names_from_other_files () =
  with_project @@ fun dir ->
  Alcotest.(check (list string))
    "greet" []
    (definitions_of (index dir) (site "caller.ml" 0 23))

let messages (index : Code_index.t) =
  index.errors
  |> List.map @@ fun ({ at; message } : Code_index.error) ->
     Format.asprintf "%a: %s" Path.pp at.path message

let a_built_project_has_no_errors () =
  reading_built_project @@ fun dir ->
  Alcotest.(check (list string)) "errors" [] (messages (index dir))

(* ocamllsp as it runs outside [dune test], in which dune doesn't look for a root
   above the directory it is in. *)
let outside_dune variables =
  running ([ "env"; "-u"; "INSIDE_DUNE" ] @ variables @ [ "ocamllsp" ])

(* A built worktree inside a checkout of the same project. *)
let a_worktree_inside_a_checkout_needs_its_own_root () =
  with_project @@ fun dir ->
  sh dir
    "git commit -q -m project && echo _build > .git/info/exclude && git \
     worktree add -q -b inner .claude/inner";
  let inner = Filename.concat (Unix.realpath dir) ".claude/inner" in
  build inner;
  let found = messages (index ~server:(outside_dune []) inner) in
  if
    not (List.exists (fun e -> Str_contains.contains e "No config found") found)
  then Alcotest.failf "expected no config, got: %s" (String.concat "\n" found);
  let server = outside_dune [ Format.asprintf "DUNE_ROOT=%s" inner ] in
  let rooted = index ~server inner in
  Alcotest.(check (list string)) "errors with a root" [] (messages rooted);
  check_definition rooted "greet" (site "caller.ml" 0 23)
    (site "library.ml" 0 4)

let a_repository_without_the_language_is_refused () =
  with_repo @@ fun dir ->
  match index dir with
  | _ -> Alcotest.fail "expected an error"
  | exception Error.Error (No_files_to_index extensions) ->
      Alcotest.(check (list string)) "extensions" [ ".ml"; ".mli" ] extensions

let tests =
  [
    case "names resolve across files and scopes"
      names_resolve_across_files_and_scopes;
    case "a definition lists its references" a_definition_lists_its_references;
    case "definitions have the source's names"
      definitions_have_the_sources_names;
    case "definitions say what they are" definitions_say_what_they_are;
    case "the number of servers doesn't change the index"
      the_number_of_servers_does_not_change_the_index;
    case "progress counts every file" progress_counts_every_file;
    case "a server that fails says how" a_server_that_fails_says_how;
    case "an unbuilt project has no names from other files"
      an_unbuilt_project_has_no_names_from_other_files;
    case "a built project has no errors" a_built_project_has_no_errors;
    case "a worktree inside a checkout needs its own root"
      a_worktree_inside_a_checkout_needs_its_own_root;
    case "a repository without the language is refused"
      a_repository_without_the_language_is_refused;
  ]
