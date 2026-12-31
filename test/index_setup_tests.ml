open Model
open Review
open Fixtures

let rust = "rust-analyzer scip . --output $SCIP_OUTDIR/rust.scip"

let dune_targets =
  "@default $(command -v ocaml-index >/dev/null && echo @ocaml-index)"

let ocaml =
  "lsp2scip --jobs 8 --output $SCIP_OUTDIR/ocaml.scip --language ml=ocaml \
   --language mli=ocaml.interface -- ocamllsp"

let python name file =
  Format.asprintf
    "npx --yes @sourcegraph/scip-python@0.6.6 index . --project-name %s \
     --output $SCIP_OUTDIR/%s.scip"
    name file

let scip_clang name =
  Format.asprintf
    "SDKROOT=$(xcrun --show-sdk-path 2>/dev/null) scip-clang \
     --compdb-path=$SCIP_OUTDIR/%s.scip.build/compile_commands.json \
     --index-output-path=$SCIP_OUTDIR/%s.scip"
    name name

let cmake =
  Format.asprintf
    "cmake -S . -B $SCIP_OUTDIR/cmake.scip.build \
     -DCMAKE_EXPORT_COMPILE_COMMANDS=ON && %s"
    (scip_clang "cmake")

let meson =
  Format.asprintf "meson setup $SCIP_OUTDIR/meson.scip.build && %s"
    (scip_clang "meson")

let make =
  Format.asprintf
    "mkdir $SCIP_OUTDIR/make.scip.build && bear --output \
     $SCIP_OUTDIR/make.scip.build/compile_commands.json -- make -B && %s"
    (scip_clang "make")

(* A repository in which git tracks these files. *)
let with_files paths f =
  with_repo @@ fun dir ->
  List.iter
    (fun path ->
      sh dir
        (Format.asprintf "mkdir -p %s" (Filename.quote (Filename.dirname path)));
      write dir path "")
    paths;
  sh dir "git add .";
  f dir

let suggested dir = with_config dir Indexes.suggest_command

let check_command name paths expected () =
  with_files paths @@ fun dir ->
  Alcotest.(check string) name expected (suggested dir).command

let expect_error kind dir =
  match suggested dir with
  | _ -> Alcotest.failf "expected %s" kind
  | exception Error.Error e ->
      Alcotest.(check string) "error" kind (Error.kind e)

let a_project_at_the_root_is_named_after_the_repository () =
  with_files [ "pyproject.toml" ] @@ fun dir ->
  Alcotest.(check string)
    "command"
    (python (Filename.basename (Unix.realpath dir)) "python")
    (suggested dir).command

let only_tracked_files_count () =
  with_repo @@ fun dir ->
  write dir "Cargo.toml" "";
  expect_error "no_projects_found" dir

let a_file_in_the_project_wins () =
  with_files [ "Cargo.toml" ] @@ fun dir ->
  write dir command_path "";
  expect_error "index_command_file_exists" dir

let running_what_it_prints_sets_the_command () =
  with_files [ "it's a dir/setup.py"; "Cargo.toml" ] @@ fun dir ->
  let printed = Cli_tests.ok ~as_:"you" dir [ "index"; "setup" ] in
  Alcotest.(check bool)
    "sets nothing itself" true
    (Option.is_none (with_config dir Indexes.command));
  sh dir printed;
  Alcotest.(check (option string))
    "command" (Some (suggested dir).command)
    (Option.map Indexes.command_line (with_config dir Indexes.command))

let apply_sets_the_command () =
  with_files [ "Cargo.toml" ] @@ fun dir ->
  Alcotest.(check string)
    "printed"
    (Format.asprintf "%s\nSet as nit.index-command in git config\n" rust)
    (Cli_tests.ok ~as_:"you" dir [ "index"; "setup"; "--apply" ]);
  Alcotest.(check (option string))
    "command" (Some rust)
    (Option.map Indexes.command_line (with_config dir Indexes.command))

let the_cli_prints_json () =
  with_files [ "Cargo.toml" ] @@ fun dir ->
  Alcotest.(check string)
    "printed"
    (Format.asprintf
       {|{"command":"%s","git_config":"git config nit.index-command '%s'"}|}
       rust rust)
    (String.trim
       (Cli_tests.ok ~as_:"you" dir [ "index"; "setup"; "-o"; "json" ]))

let tests =
  let suggests name paths expected =
    case name (check_command name paths expected)
  in
  [
    suggests "Rust" [ "Cargo.toml" ] rust;
    suggests "TypeScript" [ "tsconfig.json" ]
      "npx --yes @sourcegraph/scip-typescript@0.6.2 index --output \
       $SCIP_OUTDIR/ts.scip";
    suggests "Go" [ "go.mod" ] "scip-go --output $SCIP_OUTDIR/go.scip";
    suggests "OCaml, from the root"
      [ "dune-project"; "a/dune-project" ]
      (Format.asprintf
         "export DUNE_ROOT=$(git rev-parse --show-toplevel) && dune build %s \
          && %s"
         dune_targets ocaml);
    suggests "OCaml, with projects only below the root"
      [ "a/dune-project"; "a/inner/dune-project"; "b c/dune-project" ]
      (Format.asprintf
         "(cd a && dune build --root . %s) && (cd 'b c' && dune build --root . \
          %s) && %s"
         dune_targets dune_targets ocaml);
    suggests "C and C++ with CMake"
      [ "CMakeLists.txt"; "src/CMakeLists.txt"; "src/a.cpp" ]
      cmake;
    suggests "C and C++ with Meson"
      [ "meson.build"; "src/meson.build"; "src/a.cc" ]
      meson;
    suggests "C and C++ with Make" [ "Makefile"; "src/a.c" ] make;
    suggests "CMake, then Meson, then Make for the same sources"
      [ "CMakeLists.txt"; "Makefile"; "a.c"; "meson.build" ]
      cmake;
    suggests "a Makefile above a CMake project isn't used for its sources"
      [ "Makefile"; "native/CMakeLists.txt"; "native/a.c" ]
      (Format.asprintf "cd native && %s" cmake);
    suggests "a Makefile with sources of its own beside a CMake project"
      [ "Makefile"; "a.c"; "native/CMakeLists.txt"; "native/b.c" ]
      (Format.asprintf "(cd native && %s) && %s" cmake make);
    suggests "a Makefile without C or C++ isn't a project"
      [ "Cargo.toml"; "Makefile" ]
      rust;
    suggests ".NET solutions, in one run"
      [ "App.sln"; "src/App/App.csproj"; "tools/My Tools.slnx" ]
      "scip-dotnet index App.sln 'tools/My Tools.slnx' --output \
       $SCIP_OUTDIR/dotnet.scip";
    suggests ".NET projects without a solution, each"
      [ "App/App.csproj"; "App/Tests/Tests.vbproj" ]
      "(cd App && scip-dotnet index --output $SCIP_OUTDIR/dotnet.scip) && (cd \
       App/Tests && scip-dotnet index --output $SCIP_OUTDIR/dotnet-2.scip)";
    case "a project at the root is named after the repository"
      a_project_at_the_root_is_named_after_the_repository;
    suggests "a project in a directory"
      [ "tools/feed/pyproject.toml" ]
      (Format.asprintf "cd tools/feed && %s" (python "feed" "python"));
    suggests "a directory with two of a language's files"
      [ "a/pyproject.toml"; "a/setup.py" ]
      (Format.asprintf "cd a && %s" (python "a" "python"));
    suggests "projects within one are covered by it"
      [ "a/Cargo.toml"; "a/b/Cargo.toml" ]
      (Format.asprintf "cd a && %s" rust);
    suggests "a directory's name only starts with another's"
      [ "a/setup.py"; "a-b/setup.py" ]
      (Format.asprintf "(cd a && %s) && (cd a-b && %s)" (python "a" "python")
         (python "a-b" "python-2"));
    suggests "Go modules are indexed each"
      [ "go.mod"; "tools/go.mod" ]
      "scip-go --output $SCIP_OUTDIR/go.scip && (cd tools && scip-go --output \
       $SCIP_OUTDIR/go-2.scip)";
    suggests "several languages"
      [ "Cargo.toml"; "py/setup.py" ]
      (Format.asprintf "%s && (cd py && %s)" rust (python "py" "python"));
    suggests "a directory that needs quoting" [ "a b/Cargo.toml" ]
      (Format.asprintf "cd 'a b' && %s" rust);
    case "only tracked files count" only_tracked_files_count;
    case "a .git-nit in the project wins" a_file_in_the_project_wins;
    case "running what it prints sets the command"
      running_what_it_prints_sets_the_command;
    case "--apply sets the command" apply_sets_the_command;
    case "the CLI prints JSON" the_cli_prints_json;
  ]
