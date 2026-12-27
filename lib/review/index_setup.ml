open Model
open Types

type c_build_system = Cmake | Meson | Make
type dotnet_file = Solution | Project

type language =
  | Rust
  | Typescript
  | Go
  | Python
  | Ocaml
  | C_and_cpp of c_build_system
  | Dotnet of dotnet_file

let languages =
  [
    Rust;
    Typescript;
    Go;
    Python;
    Ocaml;
    C_and_cpp Cmake;
    C_and_cpp Meson;
    C_and_cpp Make;
    Dotnet Solution;
    Dotnet Project;
  ]

type marker = Name of string | Extension of string

(* The files at the root of a project in a language. *)
let markers = function
  | Rust -> [ Name "Cargo.toml" ]
  | Typescript -> [ Name "tsconfig.json" ]
  | Go -> [ Name "go.mod" ]
  | Python -> [ Name "pyproject.toml"; Name "setup.py" ]
  | Ocaml -> [ Name "dune-project" ]
  | C_and_cpp Cmake -> [ Name "CMakeLists.txt" ]
  | C_and_cpp Meson -> [ Name "meson.build" ]
  | C_and_cpp Make -> [ Name "Makefile"; Name "makefile"; Name "GNUmakefile" ]
  | Dotnet Solution -> [ Extension "sln"; Extension "slnx" ]
  | Dotnet Project -> [ Extension "csproj"; Extension "vbproj" ]

let marker_pattern = function
  | Name name -> name
  | Extension extension -> Format.asprintf "*.%s" extension

let all_markers =
  languages |> List.concat_map markers |> List.map marker_pattern

let is_marked_by path = function
  | Name name -> Path.file_name path = Some name
  | Extension extension -> Path.extension path = Some extension

(* The paths that are one of a language's markers. *)
let marker_paths paths language =
  paths
  |> List.filter @@ fun path ->
     List.exists (is_marked_by path) (markers language)

(* Where a language's indexer runs to cover all its projects. *)
type runs =
  | In_outermost  (** A run covers the projects in directories below it. *)
  | In_each
  | At_root  (** One run covers the repository. *)

let runs = function
  | Rust | Typescript | Python | C_and_cpp _ -> In_outermost
  | Go | Dotnet Project -> In_each
  | Ocaml | Dotnet Solution -> At_root

let is_below ~outer directory =
  (not (Path.equal outer directory)) && Path.starts_with ~prefix:outer directory

let outermost directories =
  let is_covered directory =
    List.exists (fun outer -> is_below ~outer directory) directories
  in
  List.filter (fun directory -> not (is_covered directory)) directories

(* The directories with one of a language's markers. *)
let marked paths language =
  marker_paths paths language
  |> List.filter_map Path.parent
  |> List.sort_uniq Path.compare

let is_c_or_cpp path =
  match Path.extension path with
  | Some ("c" | "cc" | "cpp" | "cxx") -> true
  | Some _ | None -> false

let is_in directories path =
  List.exists (fun prefix -> Path.starts_with ~prefix path) directories

(* The build systems used rather than this one for the sources both cover. *)
let preferred_to = function
  | Cmake -> []
  | Meson -> [ Cmake ]
  | Make -> [ Cmake; Meson ]

(* The directories a build system builds C or C++ in. A Makefile alone doesn't
   say that it does. *)
let rec built_with paths c_build_system =
  let covered =
    preferred_to c_build_system |> List.concat_map (built_with paths)
  in
  let sources =
    paths
    |> List.filter (fun path -> is_c_or_cpp path && not (is_in covered path))
  in
  marked paths (C_and_cpp c_build_system)
  |> List.filter (fun directory -> List.exists (is_in [ directory ]) sources)

(* The directories of projects, unless there are solutions, which say what
   projects there are. *)
let without_solution paths =
  match marked paths (Dotnet Solution) with
  | [] -> marked paths (Dotnet Project)
  | _ :: _ -> []

let projects paths = function
  | (Rust | Typescript | Go | Python | Ocaml | Dotnet Solution) as language ->
      marked paths language
  | C_and_cpp c_build_system -> built_with paths c_build_system
  | Dotnet Project -> without_solution paths

(* The directories to run a language's indexer in. *)
let directories paths language =
  let found = projects paths language in
  match (found, runs language) with
  | [], (In_outermost | In_each | At_root) -> []
  | _ :: _, In_outermost -> outermost found
  | _ :: _, In_each -> found
  | _ :: _, At_root -> [ Path.here ]

let is_plain = function
  | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '.' | '_' | '/' | '-' -> true
  | _ -> false

(* A word of a shell command, quoted if it has to be. *)
let word text =
  if String.for_all is_plain text then text else Filename.quote text

let base_name = function
  | Rust -> "rust"
  | Typescript -> "ts"
  | Go -> "go"
  | Python -> "python"
  | Ocaml -> "ocaml"
  | C_and_cpp Cmake -> "cmake"
  | C_and_cpp Meson -> "meson"
  | C_and_cpp Make -> "make"
  | Dotnet (Solution | Project) -> "dotnet"

(* The [n]th file a language's indexer writes, counting from 0. *)
let output language n =
  let suffix = if n = 0 then "" else Format.asprintf "-%d" (n + 1) in
  Format.asprintf "$%s/%s%s.scip" Index_command.out_dir_variable
    (base_name language) suffix

(* Writes a project's compile commands to a file in [build]. A Makefile's are
   found by running them all, even those whose output is up to date. *)
let export_compile_commands c_build_system ~build =
  match c_build_system with
  | Cmake ->
      Format.asprintf "cmake -S . -B %s -DCMAKE_EXPORT_COMPILE_COMMANDS=ON"
        build
  | Meson -> Format.asprintf "meson setup %s" build
  | Make ->
      Format.asprintf
        "mkdir %s && bear --output %s/compile_commands.json -- make -B" build
        build

(* On macOS, scip-clang finds the standard headers through [SDKROOT]. *)
let scip_clang c_build_system ~output =
  let build = Format.asprintf "%s.build" output in
  Format.asprintf
    "%s && SDKROOT=$(xcrun --show-sdk-path 2>/dev/null) scip-clang \
     --compdb-path=%s/compile_commands.json --index-output-path=%s"
    (export_compile_commands c_build_system ~build)
    build output

(* One run indexes a project once, however many of the solutions it is in. *)
let index_solutions paths ~output =
  let solutions =
    marker_paths paths (Dotnet Solution)
    |> List.map (fun path -> word (Path.to_string path))
    |> String.concat " "
  in
  Format.asprintf "scip-dotnet index %s --output %s" solutions output

(* ocamllsp finds references across files with what ocaml-index makes. It isn't
   installed everywhere, and dune fails without it, so the command looks for it
   each time it runs. *)
let dune_targets =
  "@default $(command -v ocaml-index >/dev/null && echo @ocaml-index)"

(* Dune takes the outermost project for its root, which for a worktree inside
   another checkout is that checkout. Without a project at the repository's root,
   each is built in its own directory, and dune finds it. *)
let dune_build paths =
  let build_in directory =
    if Path.equal directory Path.here then
      Format.asprintf
        "export DUNE_ROOT=$(git rev-parse --show-toplevel) && dune build %s"
        dune_targets
    else
      Format.asprintf "(cd %s && dune build --root . %s)"
        (word (Path.to_string directory))
        dune_targets
  in
  marked paths Ocaml |> outermost |> List.map build_in |> String.concat " && "

let indexer paths language ~project ~output =
  match language with
  | Rust -> Format.asprintf "rust-analyzer scip . --output %s" output
  | Typescript ->
      Format.asprintf
        "npx --yes @sourcegraph/scip-typescript@0.6.2 index --output %s" output
  | Go -> Format.asprintf "scip-go --output %s" output
  | Python ->
      Format.asprintf
        "npx --yes @sourcegraph/scip-python@0.6.6 index . --project-name %s \
         --output %s"
        (word project) output
  | Ocaml ->
      Format.asprintf
        "%s && lsp2scip --jobs 8 --output %s --language ml=ocaml --language \
         mli=ocaml.interface -- ocamllsp"
        (dune_build paths) output
  | C_and_cpp c_build_system -> scip_clang c_build_system ~output
  | Dotnet Solution -> index_solutions paths ~output
  | Dotnet Project -> Format.asprintf "scip-dotnet index --output %s" output

type step = { directory : Path.t; indexer : string }

let steps ~repository paths language =
  directories paths language
  |> List.mapi @@ fun n directory ->
     let project =
       Path.file_name directory |> Option.value ~default:repository
     in
     {
       directory;
       indexer = indexer paths language ~project ~output:(output language n);
     }

let in_directory { directory; indexer } =
  if Path.equal directory Path.here then indexer
  else Format.asprintf "cd %s && %s" (word (Path.to_string directory)) indexer

(* A step that leaves the next one in the directory it started in. *)
let in_subshell step =
  if Path.equal step.directory Path.here then step.indexer
  else Format.asprintf "(%s)" (in_directory step)

let command ~repository paths : Index_command.t option =
  match List.concat_map (steps ~repository paths) languages with
  | [] -> None
  | [ step ] -> Some (in_directory step)
  | steps -> Some (steps |> List.map in_subshell |> String.concat " && ")

let git_config (command : Index_command.t) =
  Format.asprintf "git config %s %s" Index_command.config_setting
    (Filename.quote command)
