open Model
open Code_index

module Log =
  (val Logging.source "git-nit.indexer" ~doc:"Indexing a repository's code")

let path_field = Logging.string "path" ~doc:"A file in the repository."
let files_field = Logging.int "files" ~doc:"How many files."
let names_field = Logging.int "names" ~doc:"How many names a file has."

let undefined_field =
  Logging.int "undefined"
    ~doc:"How many of the names aren't defined in the repository."

let jobs_field = Logging.int "jobs" ~doc:"How many servers run at once."
let definitions_field = Logging.int "definitions" ~doc:"How many were found."
let references_field = Logging.int "references" ~doc:"How many were found."

let command_field =
  Logging.field "command" ~doc:"The language server's command." (fun words ->
      `List (List.map (fun word -> `String word) words))

type language = { extension : string; id : string }
type server = { command : string list; languages : language list }
type progress = { indexed : int; total : int }

let ocaml =
  {
    command = [ "ocamllsp" ];
    languages =
      [
        { extension = ".ml"; id = "ocaml" };
        { extension = ".mli"; id = "ocaml.interface" };
      ];
  }

type source = { path : string; language : language; text : string }
type project = { root : string; sources : (string, source) Hashtbl.t }

let absolute project path = Filename.concat project.root path

let source project path =
  match Hashtbl.find_opt project.sources path with
  | Some source -> source
  | None -> Format.kasprintf failwith "%s isn't among the indexed files" path

let read_sources root languages paths =
  let sources = Hashtbl.create 64 in
  List.iter
    (fun path ->
      let extension = Filename.extension path in
      let file = Filename.concat root path in
      match
        List.find_opt (fun l -> String.equal l.extension extension) languages
      with
      | Some language when Sys.file_exists file ->
          let text = In_channel.with_open_bin file In_channel.input_all in
          Hashtbl.replace sources path { path; language; text }
      | Some _ | None -> ())
    paths;
  sources

let open_project repo languages =
  let elapsed = Logging.stopwatch () in
  let root = Git.root repo in
  let sources = read_sources root languages (Git.tracked_files repo) in
  if Hashtbl.length sources = 0 then
    Error.fail (No_files_to_index (List.map (fun l -> l.extension) languages));
  Log.debug (fun m ->
      m "read the files to index"
        ~tags:
          Logs.Tag.(
            empty
            |> add files_field (Hashtbl.length sources)
            |> add Logging.duration (elapsed ())));
  { root; sources }

(* A name in a file, and where the server says it is defined in the project. *)
type name = { at : site; length : int; definitions : site list }
type declaration = { at : site; definition : site }
type resolved = { names : name list; declarations : declaration list }

let is_name (token : Lsp_client.token) =
  match token.kind with
  | "keyword" | "comment" | "string" | "number" | "regexp" -> false
  | _ -> true

let site_in project (location : Lsp_client.location) =
  let prefix = Format.asprintf "%s/" project.root in
  if String.starts_with ~prefix location.path then
    let start = String.length prefix in
    let path =
      String.sub location.path start (String.length location.path - start)
    in
    if Hashtbl.mem project.sources path then
      Some { path; position = location.position }
    else None
  else None

let locate client project wanted (at : site) =
  match
    Lsp_client.locate client wanted ~path:(absolute project at.path) at.position
  with
  | Ok locations -> List.filter_map (site_in project) locations
  | Error _ -> []

(* The first name in a file for each thing it uses from another. *)
let used_from_elsewhere names =
  List.fold_left
    (fun used (name : name) ->
      List.fold_left
        (fun used (definition : site) ->
          if
            String.equal definition.path name.at.path
            || Site_map.mem definition used
          then used
          else Site_map.add definition name.at used)
        used name.definitions)
    Site_map.empty names

let declarations client project names =
  List.concat_map
    (fun (definition, use) ->
      List.filter_map
        (fun at ->
          if compare_site at definition = 0 then None
          else Some { at; definition })
        (locate client project Declaration use))
    (Site_map.bindings (used_from_elsewhere names))

let resolve_file client project { path; language; text } =
  let elapsed = Logging.stopwatch () in
  let file = absolute project path in
  Lsp_client.open_file client ~path:file ~language:language.id text;
  let names =
    List.map
      (fun (token : Lsp_client.token) ->
        let at = { path; position = token.position } in
        {
          at;
          length = token.length;
          definitions = locate client project Definition at;
        })
      (List.filter is_name (Lsp_client.tokens client ~path:file))
  in
  let declarations = declarations client project names in
  Lsp_client.close_file client ~path:file;
  Log.debug (fun m ->
      m "indexed a file"
        ~tags:
          Logs.Tag.(
            empty |> add path_field path
            |> add names_field (List.length names)
            |> add undefined_field
                 (List.length
                    (List.filter (fun name -> name.definitions = []) names))
            |> add Logging.duration (elapsed ())));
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

let resolve proc ~clock project ~command ~jobs ~on_progress =
  let queue = Queue.of_seq (Hashtbl.to_seq_values project.sources) in
  let on_file = count_files project on_progress in
  let work _ =
    Eio.Switch.run @@ fun sw ->
    let client = Lsp_client.start ~sw proc ~clock ~command ~root:project.root in
    resolve_queue client project queue ~on_file
  in
  let files = List.concat (Eio.Fiber.List.map work (List.init jobs Fun.id)) in
  {
    names =
      List.concat_map (fun file -> file.names) files
      |> List.sort (fun (a : name) (b : name) -> compare_site a.at b.at);
    declarations =
      List.concat_map (fun file -> file.declarations) files
      |> List.sort_uniq (fun a b ->
          match compare_site a.at b.at with
          | 0 -> compare_site a.definition b.definition
          | order -> order);
  }

let text_at project (at : site) length =
  let { text; _ } = source project at.path in
  match List.nth_opt (String.split_on_char '\n' text) at.position.line with
  | Some line when at.position.byte + length <= String.length line ->
      Some (String.sub line at.position.byte length)
  | Some _ | None -> None

let uses names =
  List.concat_map
    (fun { at; length; definitions } ->
      List.filter_map
        (fun definition ->
          if compare_site at definition = 0 then None
          else Some { at; length; kind = Use; definition })
        definitions)
    names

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

let definitions project lengths uses =
  List.fold_left
    (fun found (use : reference) ->
      Site_map.update use.definition
        (function
          | Some (Some _ as name) -> Some name
          | Some None | None -> Some (definition_name project lengths use))
        found)
    Site_map.empty uses
  |> Site_map.bindings
  |> List.map (fun (at, name) : definition -> { at; name })

let declared lengths { at; definition } =
  let length = Option.value (Site_map.find_opt at lengths) ~default:0 in
  { at; length; kind = Declaration; definition }

let files project : file list =
  Hashtbl.to_seq_values project.sources
  |> Seq.map (fun { path; language; _ } : file ->
      { path; language = language.id })
  |> List.of_seq
  |> List.sort (fun (a : file) (b : file) -> String.compare a.path b.path)

let log_started project ~command ~jobs =
  Log.info (fun m ->
      m "indexing the repository"
        ~tags:
          Logs.Tag.(
            empty
            |> add files_field (Hashtbl.length project.sources)
            |> add jobs_field jobs |> add command_field command))

let log_indexed index elapsed =
  Log.info (fun m ->
      m "indexed the repository"
        ~tags:
          Logs.Tag.(
            empty
            |> add files_field (List.length index.files)
            |> add definitions_field (List.length index.definitions)
            |> add references_field (List.length index.references)
            |> add Logging.duration elapsed))

let index proc ~clock repo { command; languages } ~jobs ~on_progress =
  let elapsed = Logging.stopwatch () in
  let project = open_project repo languages in
  log_started project ~command ~jobs;
  let { names; declarations } =
    resolve proc ~clock project ~command ~jobs ~on_progress
  in
  let uses = uses names in
  if uses = [] then
    Error.fail (Language_server_failed (List.hd command, No_definitions));
  let lengths =
    List.fold_left
      (fun lengths (name : name) -> Site_map.add name.at name.length lengths)
      Site_map.empty names
  in
  let index =
    {
      files = files project;
      definitions = definitions project lengths uses;
      references =
        List.stable_sort
          (fun (a : reference) (b : reference) -> compare_site a.at b.at)
          (uses @ List.map (declared lengths) declarations);
    }
  in
  log_indexed index (elapsed ());
  index
