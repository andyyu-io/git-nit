open Model
open Types

type language = Rust | Typescript | Go | Python | Ocaml

let languages = [ Rust; Typescript; Go; Python; Ocaml ]

(* The files at the root of a project in a language. *)
let markers = function
  | Rust -> [ "Cargo.toml" ]
  | Typescript -> [ "tsconfig.json" ]
  | Go -> [ "go.mod" ]
  | Python -> [ "pyproject.toml"; "setup.py" ]
  | Ocaml -> [ "dune-project" ]

let all_markers = List.concat_map markers languages

(* Where a language's indexer runs to cover all its projects. *)
type runs =
  | In_outermost  (** A run covers the projects in directories below it. *)
  | In_each
  | At_root  (** One run covers the repository. *)

let runs = function
  | Rust | Typescript | Python -> In_outermost
  | Go -> In_each
  | Ocaml -> At_root

let root = "."

let is_below ~outer directory =
  (not (String.equal outer directory))
  && (String.equal outer root
     || String.starts_with ~prefix:(Format.asprintf "%s/" outer) directory)

let outermost directories =
  let is_covered directory =
    List.exists (fun outer -> is_below ~outer directory) directories
  in
  List.filter (fun directory -> not (is_covered directory)) directories

(* The directories to run a language's indexer in. *)
let directories paths language =
  let is_marker path = List.mem (Filename.basename path) (markers language) in
  let found =
    List.sort_uniq String.compare
      (List.map Filename.dirname (List.filter is_marker paths))
  in
  match (found, runs language) with
  | [], (In_outermost | In_each | At_root) -> []
  | _ :: _, In_outermost -> outermost found
  | _ :: _, In_each -> found
  | _ :: _, At_root -> [ root ]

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

(* The [n]th file a language's indexer writes, counting from 0. *)
let output language n =
  let suffix = if n = 0 then "" else Format.asprintf "-%d" (n + 1) in
  Format.asprintf "$%s/%s%s.scip" Index_command.out_dir_variable
    (base_name language) suffix

let indexer language ~project ~output =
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
        "lsp2scip --output %s --language ml=ocaml --language \
         mli=ocaml.interface -- ocamllsp"
        output

type step = { directory : string; indexer : string }

let steps ~repository paths language =
  List.mapi
    (fun n directory ->
      let project =
        if String.equal directory root then repository
        else Filename.basename directory
      in
      {
        directory;
        indexer = indexer language ~project ~output:(output language n);
      })
    (directories paths language)

let in_directory { directory; indexer } =
  if String.equal directory root then indexer
  else Format.asprintf "cd %s && %s" (word directory) indexer

(* A step that leaves the next one in the directory it started in. *)
let in_subshell step =
  if String.equal step.directory root then step.indexer
  else Format.asprintf "(%s)" (in_directory step)

let command ~repository paths : Index_command.t option =
  match List.concat_map (steps ~repository paths) languages with
  | [] -> None
  | [ step ] -> Some (in_directory step)
  | steps -> Some (String.concat " && " (List.map in_subshell steps))

let git_config (command : Index_command.t) =
  Format.asprintf "git config %s %s" Index_command.config_setting
    (Filename.quote command)
