open Model
open Code_index

module Log =
  (val Logging.source "git-nit.indexer" ~doc:"Indexing a repository's code")

let path_field = Logging.path "path" ~doc:"A file in the repository."
let files_field = Logging.int "files" ~doc:"How many files."
let names_field = Logging.int "names" ~doc:"How many names a file has."

let undefined_field =
  Logging.int "undefined"
    ~doc:"How many of the names aren't defined in the repository."

let jobs_field = Logging.int "jobs" ~doc:"How many servers run at once."
let definitions_field = Logging.int "definitions" ~doc:"How many were found."
let references_field = Logging.int "references" ~doc:"How many were found."
let error_field = Logging.string "error" ~doc:"The first error."

let command_field =
  Logging.field "command" ~doc:"The language server's command." @@ fun words ->
  `List (List.map (fun word -> `String word) words)

type language = { extension : string; id : string }
type server = { command : string list; languages : language list }
type progress = { indexed : int; total : int }

let ocaml =
  {
    command = [ "ocamllsp" ];
    languages =
      [
        { extension = "ml"; id = "ocaml" };
        { extension = "mli"; id = "ocaml.interface" };
      ];
  }

type source = {
  path : Path.t;
  language : language;
  text : string;
  lines : string array;
}

type project = { root : Path.t; sources : (Path.t, source) Hashtbl.t }

let source project path =
  match Hashtbl.find_opt project.sources path with
  | Some source -> source
  | None ->
      Format.kasprintf failwith "%a isn't among the indexed files" Path.pp path

let language_of languages path =
  Option.bind (Path.extension path) @@ fun extension ->
  List.find_opt (fun l -> String.equal l.extension extension) languages

let read_sources fs root languages paths =
  let sources = Hashtbl.create 64 in
  paths
  |> List.iter (fun path ->
      let absolute = Path.join root path in
      match language_of languages path with
      | Some language when Fs.exists fs absolute ->
          let text = Fs.read fs absolute in
          let lines = String.split_on_char '\n' text |> Array.of_list in
          Hashtbl.replace sources path { path; language; text; lines }
      | Some _ | None -> ());
  sources

let open_project fs repo languages =
  let elapsed = Logging.stopwatch () in
  let root = Git.root repo in
  let sources = read_sources fs root languages (Git.tracked_files repo) in
  if Hashtbl.length sources = 0 then
    Error.fail
      (No_files_to_index
         (List.map (fun l -> Format.asprintf ".%s" l.extension) languages));
  Log.debug (fun m ->
      m "read the files to index"
        [ files_field (Hashtbl.length sources); Logging.duration (elapsed ()) ]);
  { root; sources }

(* A name in a file, and where the server says it is defined in the project. *)
type name = {
  at : site;
  length : int;
  definitions : site list;
  documentation : string option;  (** Only if it was asked for. *)
}

type declaration = { at : site; definition : site }
type resolved = { names : name list; declarations : declaration list }

(* What one server found. *)
type answers = { resolved : resolved list; errors : error list }

let is_name (token : Lsp_client.token) =
  match token.kind with
  | "keyword" | "comment" | "string" | "number" | "regexp" -> false
  | _ -> true

let site_in project (location : Lsp_client.location) =
  match Path.strip_prefix ~prefix:project.root location.path with
  | Some path when Hashtbl.mem project.sources path ->
      Some { path; position = location.position }
  | Some _ | None -> None

(* Where the server says a name is, in the project or outside it. *)
let locations client project wanted (at : site) =
  match
    Lsp_client.locate client wanted
      ~path:(Path.join project.root at.path)
      at.position
  with
  | Ok locations -> locations
  | Error _ -> []

let locate client project wanted at =
  locations client project wanted at |> List.filter_map (site_in project)

(* The first name in a file for each thing it uses from another. *)
let used_from_elsewhere names =
  names
  |> List.fold ~init:Site_map.empty @@ fun used (name : name) ->
     name.definitions
     |> List.fold ~init:used @@ fun used (definition : site) ->
        if
          Path.equal definition.path name.at.path
          || Site_map.mem definition used
        then used
        else Site_map.add definition name.at used

let declarations client project names =
  used_from_elsewhere names |> Site_map.bindings
  |> List.concat_map @@ fun (definition, use) ->
     locate client project Declaration use
     |> List.filter_map @@ fun at ->
        if compare_site at definition = 0 then None else Some { at; definition }

(* A constructor or a field: ocamllsp says what one is where it is used, but not
   where it is defined. *)
let is_member (token : Lsp_client.token) =
  match token.kind with "enumMember" | "property" -> true | _ -> false

(* Whether this is the first use in a file of something the project defines. *)
let is_first_use seen at definitions =
  let used = List.filter (fun d -> compare_site d at <> 0) definitions in
  let is_first = List.exists (fun d -> not (Hashtbl.mem seen d)) used in
  List.iter (fun d -> Hashtbl.replace seen d ()) used;
  is_first

(* A definition or a declaration, which is located nowhere else. *)
let is_defining project at found =
  found
  |> List.for_all @@ fun location ->
     match site_in project location with
     | Some site -> compare_site site at = 0
     | None -> false

let hover client project (at : site) =
  match
    Lsp_client.hover client ~path:(Path.join project.root at.path) at.position
  with
  | Ok documentation -> documentation
  | Error _ -> None

let resolve_name client project seen path (token : Lsp_client.token) =
  let at = { path; position = token.position } in
  let found = locations client project Definition at in
  let definitions = List.filter_map (site_in project) found in
  let documentation =
    if
      is_defining project at found
      || (is_member token && is_first_use seen at definitions)
    then hover client project at
    else None
  in
  { at; length = token.length; definitions; documentation }

let resolve_file client project { path; language; text; _ } =
  let elapsed = Logging.stopwatch () in
  let absolute = Path.join project.root path in
  Lsp_client.open_file client ~path:absolute ~language:language.id text;
  let names =
    Lsp_client.tokens client ~path:absolute
    |> List.filter is_name
    |> List.map (resolve_name client project (Hashtbl.create 64) path)
  in
  let declarations = declarations client project names in
  Lsp_client.close_file client ~path:absolute;
  Log.debug (fun m ->
      m "indexed a file"
        [
          path_field path;
          names_field (List.length names);
          undefined_field
            (List.length
               (List.filter (fun name -> name.definitions = []) names));
          Logging.duration (elapsed ());
        ]);
  { names; declarations }

let rec resolve_queue client project queue ~on_file =
  match Queue.take_opt queue with
  | None -> []
  | Some source ->
      let resolved = resolve_file client project source in
      on_file ();
      resolved :: resolve_queue client project queue ~on_file

(* Reports that no file is done; what it returns reports one more. *)
let count_files project on_progress =
  let total = Hashtbl.length project.sources in
  let indexed = ref 0 in
  on_progress { indexed = 0; total };
  fun () ->
    incr indexed;
    on_progress { indexed = !indexed; total }

(* The largest first, so that no server is left with one at the end while the
   others have nothing to do. *)
let largest_first sources =
  Hashtbl.to_seq_values sources
  |> List.of_seq
  |> List.sort (fun a b ->
      match Int.compare (String.length b.text) (String.length a.text) with
      | 0 -> Path.compare a.path b.path
      | order -> order)

let errors client project =
  Lsp_client.errors client
  |> List.filter_map
       (fun (path, ({ position; message } : Lsp_client.diagnostic)) ->
         site_in project { path; position }
         |> Option.map @@ fun at -> { at; message })

let resolve proc ~clock project ~command ~jobs ~on_progress =
  let queue = largest_first project.sources |> List.to_seq |> Queue.of_seq in
  let on_file = count_files project on_progress in
  let work _ =
    Eio.Switch.run @@ fun sw ->
    let client = Lsp_client.start ~sw proc ~clock ~command ~root:project.root in
    let resolved = resolve_queue client project queue ~on_file in
    { resolved; errors = errors client project }
  in
  let answers = List.init jobs Fun.id |> Eio.Fiber.List.map work in
  let files = List.concat_map (fun answers -> answers.resolved) answers in
  let errors =
    answers
    |> List.concat_map (fun (answers : answers) -> answers.errors)
    |> List.stable_sort (fun (a : error) (b : error) -> compare_site a.at b.at)
  in
  let names =
    files
    |> List.concat_map (fun file -> file.names)
    |> List.sort (fun (a : name) (b : name) -> compare_site a.at b.at)
  in
  let declarations =
    files
    |> List.concat_map (fun file -> file.declarations)
    |> List.sort_uniq (fun a b ->
        match compare_site a.at b.at with
        | 0 -> compare_site a.definition b.definition
        | order -> order)
  in
  ({ names; declarations }, errors)

let text_at project (at : site) length =
  let { lines; _ } = source project at.path in
  let { line; byte } = at.position in
  if line < Array.length lines && byte + length <= String.length lines.(line)
  then Some (String.sub lines.(line) byte length)
  else None

let uses names =
  names
  |> List.concat_map @@ fun { at; length; definitions; documentation = _ } ->
     definitions
     |> List.filter_map @@ fun definition ->
        if compare_site at definition = 0 then None
        else Some { at; length; kind = Use; definition }

(* A definition's name as the source has it: the server's token there, or else
   the text there if it's what a use calls it. *)
let definition_name project lengths (use : reference) =
  match Site_map.find_opt use.definition lengths with
  | Some length -> text_at project use.definition length
  | None ->
      let defined_as = text_at project use.definition use.length in
      if
        Option.equal String.equal defined_as (text_at project use.at use.length)
      then defined_as
      else None

(* What each definition is: as its declaration has it, whose documentation is
   what an interface says of it, else as the definition itself does, else as its
   first use does. *)
let documentation { names; declarations } =
  let add site documentation found =
    match documentation with
    | Some text when not (Site_map.mem site found) ->
        Site_map.add site text found
    | Some _ | None -> found
  in
  let at_names =
    names
    |> List.fold ~init:Site_map.empty @@ fun found (name : name) ->
       add name.at name.documentation found
  in
  let declared =
    declarations
    |> List.fold ~init:Site_map.empty @@ fun found { at; definition } ->
       add definition (Site_map.find_opt at at_names) found
  in
  let declared_or_defined =
    Site_map.union (fun _ declared _ -> Some declared) declared at_names
  in
  names
  |> List.fold ~init:declared_or_defined @@ fun found (name : name) ->
     name.definitions
     |> List.fold ~init:found @@ fun found definition ->
        add definition name.documentation found

let definitions project lengths documentation uses =
  uses
  |> List.fold ~init:Site_map.empty (fun found (use : reference) ->
      found
      |> Site_map.update use.definition @@ function
         | Some (Some _ as name) -> Some name
         | Some None | None -> Some (definition_name project lengths use))
  |> Site_map.bindings
  |> List.map @@ fun (at, name) : definition ->
     { at; name; documentation = Site_map.find_opt at documentation }

let declared lengths { at; definition } =
  let length = Site_map.find_opt at lengths |> Option.value ~default:0 in
  { at; length; kind = Declaration; definition }

let files project : file list =
  Hashtbl.to_seq_values project.sources
  |> Seq.map (fun { path; language; _ } : file ->
      { path; language = language.id })
  |> List.of_seq
  |> List.sort (fun (a : file) (b : file) -> Path.compare a.path b.path)

let log_started project ~command ~jobs =
  Log.info @@ fun m ->
  m "indexing the repository"
    [
      files_field (Hashtbl.length project.sources);
      jobs_field jobs;
      command_field command;
    ]

let log_indexed index elapsed =
  Log.info @@ fun m ->
  m "indexed the repository"
    [
      files_field (List.length index.files);
      definitions_field (List.length index.definitions);
      references_field (List.length index.references);
      Logging.duration elapsed;
    ]

let warn_of_errors command (errors : error list) =
  match errors with
  | [] -> ()
  | first :: _ ->
      let files =
        errors
        |> List.map (fun (error : error) -> error.at.path)
        |> List.sort_uniq Path.compare
      in
      Log.warn @@ fun m ->
      m "the language server found errors, so names may be missing"
        [
          command_field command;
          files_field (List.length files);
          path_field first.at.path;
          error_field first.message;
        ]

let index proc ~clock ~fs repo { command; languages } ~jobs ~on_progress =
  let elapsed = Logging.stopwatch () in
  let project = open_project fs repo languages in
  log_started project ~command ~jobs;
  let ({ names; declarations } as resolved), errors =
    resolve proc ~clock project ~command ~jobs ~on_progress
  in
  warn_of_errors command errors;
  let uses = uses names in
  if uses = [] then
    Error.fail (Language_server_failed (List.hd command, No_definitions));
  let lengths =
    names
    |> List.fold ~init:Site_map.empty @@ fun lengths (name : name) ->
       Site_map.add name.at name.length lengths
  in
  let index =
    {
      files = files project;
      definitions = definitions project lengths (documentation resolved) uses;
      references =
        uses @ List.map (declared lengths) declarations
        |> List.stable_sort (fun (a : reference) (b : reference) ->
            compare_site a.at b.at);
      errors;
    }
  in
  log_indexed index (elapsed ());
  index
