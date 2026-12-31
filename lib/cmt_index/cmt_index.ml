open Indexer
open Code_index
module Local_store = Ocaml_utils.Local_store
module Shape = Ocaml_typing.Shape
module Shape_reduce = Ocaml_typing.Shape_reduce
module Uid = Shape.Uid

module Log =
  (val Logging.source "git-nit.cmt-index" ~doc:"Indexing OCaml's .cmt files")

let files_field = Logging.int "files" ~doc:"How many files."
let path_field = Logging.path "path" ~doc:"A file in the repository."
let definitions_field = Logging.int "definitions" ~doc:"How many were found."
let references_field = Logging.int "references" ~doc:"How many were found."

type failure = Not_built of Path.t | Unreadable of Path.t

exception Failed of failure

let message = function
  | Not_built directory ->
      Format.asprintf
        "`%a` has no `.cmt` files: build the project with `dune build` first"
        Path.pp directory
  | Unreadable path ->
      Format.asprintf
        "`%a` isn't from OCaml %s, the only version this `cmt2scip` reads"
        Path.pp path Sys.ocaml_version

(* {1 Sources} *)

type project = {
  prefix : Path.t;  (** The dune project's root, from the repository's. *)
  sources : (Path.t, string array) Hashtbl.t;  (** Lines, by path. *)
  stale : Path.t list;
}

let language path =
  match Path.extension path with
  | Some "ml" -> Some "ocaml"
  | Some "mli" -> Some "ocaml.interface"
  | Some _ | None -> None

let in_repository project path = Path.join project.prefix path

(* Dune compiles a copy of each source, so one that differs has changed since. *)
let is_stale fs ~build path text =
  let copy = Path.join build path in
  Fs.is_file fs copy && not (String.equal (Fs.read fs copy) text)

let open_project fs repo ~root ~build =
  let repository = Git.root repo in
  let prefix =
    match Path.strip_prefix ~prefix:repository root with
    | Some prefix -> prefix
    | None ->
        Format.kasprintf failwith "%a isn't in %a" Path.pp root Path.pp
          repository
  in
  let sources = Hashtbl.create 64 in
  let stale =
    Git.tracked_files repo
    |> List.filter @@ fun path ->
       let absolute = Path.join repository path in
       match (language path, Path.strip_prefix ~prefix path) with
       | Some _, Some from_root when Fs.is_file fs absolute ->
           let text = Fs.read fs absolute in
           Hashtbl.replace sources path
             (String.split_on_char '\n' text |> Array.of_list);
           is_stale fs ~build from_root text
       | Some _, (Some _ | None) | None, _ -> false
  in
  { prefix; sources; stale }

let text_is lines { line; byte } text =
  line < Array.length lines
  && byte >= 0
  && byte + String.length text <= String.length lines.(line)
  && String.equal (String.sub lines.(line) byte (String.length text)) text

(* Where the source has a name the compiler located. The location of an operator
   can include its parentheses, and that of code a ppx made can be of something
   else. *)
let site project text ({ site; length } : Compiled.span) =
  let path = in_repository project site.path in
  Option.bind (Hashtbl.find_opt project.sources path) @@ fun lines ->
  let { line; byte } = site.position in
  List.init
    (max 1 (length - String.length text + 1))
    (fun n -> { line; byte = byte + n })
  |> List.find_opt (fun position -> text_is lines position text)
  |> Option.map @@ fun position -> { path; position }

(* {1 Compilation units} *)

type unit_ = {
  directory : Path.t;
  parts : Compiled.t list;  (** From its [.cmt] and its [.cmti]. *)
  names : Compiled.name Uid.Tbl.t;
  definitions : Uid.t Uid.Tbl.t;  (** By the uid of a declaration. *)
}

type units = {
  by_directory : (Path.t * string, unit_) Hashtbl.t;
  by_name : (string, unit_) Hashtbl.t;
}

let rec compiled_files fs directory =
  let entries = try Fs.read_dir fs directory with Eio.Io _ -> [] in
  entries
  |> List.concat_map @@ fun entry ->
     let path = Path.join directory entry in
     match Path.extension path with
     | Some ("cmt" | "cmti") -> [ path ]
     | Some _ | None ->
         if Fs.is_file fs path then [] else compiled_files fs path

let read_compiled path =
  match Compiled.read path with
  | Some compiled -> compiled
  | None -> raise (Failed (Unreadable path))

let make_unit directory parts =
  let names = Uid.Tbl.create 64 in
  let definitions = Uid.Tbl.create 64 in
  parts
  |> List.iter (fun (part : Compiled.t) ->
      part.names
      |> List.iter (fun (name : Compiled.name) ->
          if not (Uid.Tbl.mem names name.uid) then
            Uid.Tbl.replace names name.uid name);
      part.links
      |> List.iter (fun ({ definition; declaration } : Compiled.link) ->
          Uid.Tbl.replace definitions declaration definition));
  { directory; parts; names; definitions }

let read_units fs build =
  let files = compiled_files fs build in
  if files = [] then raise (Failed (Not_built build));
  let parts = Hashtbl.create 64 in
  files
  |> List.iter (fun path ->
      let directory = Option.value (Path.parent path) ~default:build in
      let compiled = read_compiled path in
      let key = (directory, compiled.name) in
      let others = Hashtbl.find_opt parts key |> Option.value ~default:[] in
      Hashtbl.replace parts key (others @ [ compiled ]));
  let by_directory = Hashtbl.create 64 in
  let by_name = Hashtbl.create 64 in
  parts
  |> Hashtbl.iter (fun ((directory, name) as key) parts ->
      let unit_ = make_unit directory parts in
      Hashtbl.replace by_directory key unit_;
      Hashtbl.add by_name name unit_);
  { by_directory; by_name }

(* Two executables can each have a unit [Dune__exe__Main], but nothing outside an
   executable's directory uses it. *)
let find_unit units ~from name =
  match Hashtbl.find_opt units.by_directory (from.directory, name) with
  | Some unit_ -> Some unit_
  | None -> (
      match Hashtbl.find_all units.by_name name with
      | [ unit_ ] -> Some unit_
      | [] | _ :: _ :: _ -> None)

let source_with unit_ extension =
  unit_.parts
  |> List.find_map @@ fun (part : Compiled.t) ->
     Option.bind part.source @@ fun source ->
     (* A ppx's output is [a.pp.ml]. *)
     match (Path.file_prefix source, Path.extension source) with
     | Some prefix, Some found when String.equal found extension ->
         let directory =
           Path.parent source |> Option.value ~default:Path.here
         in
         Path.of_string (Format.asprintf "%s.%s" prefix extension)
         |> Path.join directory |> Option.some
     | (Some _ | None), (Some _ | None) -> None

let file_site project unit_ extension =
  Option.bind (source_with unit_ extension) @@ fun source ->
  let path = in_repository project source in
  if Hashtbl.mem project.sources path then
    Some { path; position = { line = 0; byte = 0 } }
  else None

(* {1 Definitions} *)

let details ~signature ~comment =
  let code = Option.map (Format.asprintf "```ocaml\n%s\n```") signature in
  match List.filter_map Fun.id [ code; comment ] with
  | [] -> None
  | parts -> Some (String.concat "\n***\n" parts)

let define project (name : Compiled.name) : definition option =
  site project name.text name.at
  |> Option.map @@ fun at ->
     {
       at;
       name = Some name.text;
       documentation = details ~signature:name.signature ~comment:name.comment;
     }

let file_definition project unit_ : definition option =
  let at =
    match file_site project unit_ "ml" with
    | Some at -> Some at
    | None -> file_site project unit_ "mli"
  in
  at |> Option.map @@ fun at -> { at; name = None; documentation = None }

let rec resolve project units ~from (uid : Uid.t) =
  match uid with
  | Internal | Predef _ -> None
  | Compilation_unit name ->
      Option.bind (find_unit units ~from name) (file_definition project)
  | Item { comp_unit; _ } | Local_opaque_item { comp_unit; _ } -> (
      Option.bind (find_unit units ~from comp_unit) @@ fun unit_ ->
      let own () =
        Option.bind (Uid.Tbl.find_opt unit_.names uid) (define project)
      in
      match Uid.Tbl.find_opt unit_.definitions uid with
      | Some definition -> (
          match resolve project units ~from:unit_ definition with
          | Some defined -> Some (declared_as (own ()) defined)
          | None -> own ())
      | None -> own ())

(* What a definition is, as its interface says it. *)
and declared_as (declared : definition option) (defined : definition) =
  match declared with
  | Some { documentation = Some _ as documentation; _ } ->
      { defined with documentation }
  | Some { documentation = None; _ } | None -> defined

(* {1 References} *)

type found = { reference : reference; definition : definition }

let uses project units unit_ (part : Compiled.t) =
  let module Reduce = Shape_reduce.Make (struct
    let fuel = 10

    let read_unit_shape ~unit_name =
      Option.bind (find_unit units ~from:unit_ unit_name) @@ fun found ->
      found.parts |> List.find_map @@ fun (part : Compiled.t) -> part.shape
  end) in
  let resolve_target (target : Shape_reduce.result) =
    let reduced =
      match target with
      | Unresolved shape -> Reduce.reduce_for_uid part.env shape
      | _ -> target
    in
    let uid, _ =
      Merlin_analysis.Locate.uid_of_result ~traverse_aliases:true reduced
    in
    Option.bind uid (resolve project units ~from:unit_)
  in
  part.uses
  |> List.filter_map @@ fun ({ text; at; target } : Compiled.use) ->
     Option.bind (site project text at) @@ fun at ->
     resolve_target target
     |> Option.map @@ fun (definition : definition) ->
        {
          reference =
            {
              at;
              length = String.length text;
              kind = Use;
              definition = definition.at;
            };
          definition;
        }

let declaration at length (definition : definition) =
  {
    reference = { at; length; kind = Declaration; definition = definition.at };
    definition;
  }

let declarations project units unit_ =
  let names =
    Uid.Tbl.to_seq_values unit_.names
    |> List.of_seq
    |> List.filter (fun (name : Compiled.name) ->
        Uid.Tbl.mem unit_.definitions name.uid)
    |> List.filter_map @@ fun (name : Compiled.name) ->
       match
         ( site project name.text name.at,
           resolve project units ~from:unit_ name.uid )
       with
       | Some at, Some definition ->
           Some (declaration at (String.length name.text) definition)
       | (Some _ | None), (Some _ | None) -> None
  in
  match (file_site project unit_ "mli", file_definition project unit_) with
  | Some at, Some definition -> declaration at 0 definition :: names
  | (Some _ | None), (Some _ | None) -> names

let compare_reference (a : reference) (b : reference) =
  match compare_site a.at b.at with
  | 0 -> compare_site a.definition b.definition
  | order -> order

let is_elsewhere { reference; _ } =
  compare_site reference.at reference.definition <> 0

(* Declarations come first, as [definitions] keeps the first documentation it
   finds, and only they are sure to have the interface's. *)
let find project units =
  let all =
    Hashtbl.to_seq units.by_directory
    |> List.of_seq
    |> List.sort (fun ((a, a_name), _) ((b, b_name), _) ->
        match Path.compare a b with
        | 0 -> String.compare a_name b_name
        | order -> order)
    |> List.map (fun (_, unit_) -> unit_)
  in
  let uses_in unit_ = List.concat_map (uses project units unit_) unit_.parts in
  List.concat_map (declarations project units) all @ List.concat_map uses_in all
  |> List.filter is_elsewhere

let definitions found =
  found
  |> List.fold ~init:Site_map.empty (fun definitions { definition; _ } ->
      definitions
      |> Site_map.update definition.at @@ function
         | Some ({ documentation = Some _; _ } as known) -> Some known
         | Some { documentation = None; _ } | None -> Some definition)
  |> Site_map.bindings
  |> List.map @@ fun (_, definition) -> definition

(* {1 The index} *)

let files project : file list =
  Hashtbl.to_seq_keys project.sources
  |> List.of_seq |> List.sort Path.compare
  |> List.filter_map @@ fun path ->
     language path |> Option.map @@ fun language : file -> { path; language }

let stale_error path : error =
  {
    at = { path; position = { line = 0; byte = 0 } };
    message = "The file has changed since it was built.";
  }

let warn_of_unbuilt project units (files : file list) =
  let built = Hashtbl.create 64 in
  units.by_directory
  |> Hashtbl.iter (fun _ unit_ ->
      [ "ml"; "mli" ]
      |> List.iter @@ fun extension ->
         source_with unit_ extension
         |> Option.iter @@ fun source ->
            Hashtbl.replace built (in_repository project source) ());
  match
    List.filter (fun (file : file) -> not (Hashtbl.mem built file.path)) files
  with
  | [] -> ()
  | first :: _ as unbuilt ->
      Log.warn @@ fun m ->
      m "some files weren't built, so their names are missing"
        [ files_field (List.length unbuilt); path_field first.path ]

let index ~fs repo ~root =
  (* Printing a type can look others up, which the compiler's libraries do only
     with a store for what they find. *)
  Local_store.with_store (Local_store.fresh ()) @@ fun () ->
  let elapsed = Logging.stopwatch () in
  let build = Path.(root / "_build/default") in
  let units = read_units fs build in
  let project = open_project fs repo ~root ~build in
  let files = files project in
  warn_of_unbuilt project units files;
  let found = find project units in
  let index =
    {
      files;
      definitions = definitions found;
      references =
        List.map (fun { reference; _ } -> reference) found
        |> List.sort_uniq compare_reference;
      errors = List.map stale_error project.stale;
    }
  in
  Log.info (fun m ->
      m "indexed the repository"
        [
          files_field (List.length files);
          definitions_field (List.length index.definitions);
          references_field (List.length index.references);
          Logging.duration (elapsed ());
        ]);
  index
