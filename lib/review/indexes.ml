open Model
open Navigation
open Storage
open Types

type command =
  | From_file of index_command_source
  | From_git_config of Index_command.t

let command_line = function
  | From_file { source = _; command } | From_git_config command -> command

let has_command_file session =
  Fs.exists
    (Eio.Stdenv.fs (Context.stdenv session))
    (Path.join (Git.root (Context.repo session)) Index_command.path)

let command_in_file session =
  let repo = Context.repo session in
  Option.map
    (fun command -> From_file { source = Git.root repo; command })
    (Git.config_value ~source:(File Index_command.path) repo
       Index_command.setting)

let command_in_git_config session =
  Option.map
    (fun command -> From_git_config command)
    (Git.config_value (Context.repo session) Index_command.config_setting)

let command session =
  if has_command_file session then command_in_file session
  else command_in_git_config session

let command_or ~fallback session =
  command (if has_command_file session then session else fallback)

let has_command_at session commit =
  match Git.file (Context.repo session) commit Index_command.path with
  | None -> Option.is_some (command session)
  | Some file ->
      Option.is_some
        (Git.config_value ~source:(Blob file.blob) (Context.repo session)
           Index_command.setting)

let approved session command =
  match
    Git.config_value (Context.repo session)
      (Index_command.approved_setting command)
  with
  | None -> None
  | Some "y" -> Some true
  | Some "n" -> Some false
  | Some value -> Error.fail (Invalid_index_approval (command, value))

type permission =
  | Allowed
  | Denied of index_command_source
  | Unanswered of index_command_source

let permission session = function
  | From_git_config _ -> Allowed
  | From_file source -> (
      match approved session source.command with
      | Some true -> Allowed
      | Some false -> Denied source
      | None -> Unanswered source)

let require_command session =
  match command session with
  | Some command -> command
  | None -> Error.fail No_index_command

let command_to_answer session =
  match require_command session with
  | From_file { source = _; command } -> command
  | From_git_config command -> Error.fail (Index_command_in_git_config command)

let approve_command session ~approved =
  let command = command_to_answer session in
  Git.set_local_config (Context.repo session)
    (Index_command.approved_setting command)
    (if approved then "y" else "n");
  Log.info (fun m ->
      m "%s the index command"
        (if approved then "allowed" else "denied")
        ~tags:Logs.Tag.(empty |> add Log.command command));
  command

type setup = { command : Index_command.t; git_config : string }

let suggest_command session =
  if has_command_file session then Error.fail Index_command_file_exists;
  let repo = Context.repo session in
  let repository =
    let root = Git.root repo in
    Option.value (Path.file_name root) ~default:(Path.to_string root)
  in
  match Index_setup.command ~repository (Git.tracked_files repo) with
  | Some command -> { command; git_config = Index_setup.git_config command }
  | None -> Error.fail (No_projects_found Index_setup.all_markers)

let require_allowed session command =
  match permission session command with
  | Allowed -> ()
  | Denied { source = _; command } | Unanswered { source = _; command } ->
      Error.fail (Index_command_not_allowed command)

type indexed = Indexing.indexed = {
  commit : Oid.t;
  files : int;
  occurrences : int;
}

let run session command ~log =
  require_allowed session command;
  let indexed =
    Indexing.run (Context.stdenv session) (Context.repo session)
      (command_line command) ~log
  in
  Log.info (fun m ->
      m "indexed a commit"
        ~tags:
          Logs.Tag.(
            empty
            |> add Log.commit indexed.commit
            |> add Log.files indexed.files
            |> add Log.occurrences indexed.occurrences));
  indexed

let exists session commit =
  Lookup.is_indexed (Context.stdenv session) (Context.repo session) commit

type checkout = {
  commit : Oid.t;
  review : Review_id.t option;
  worktree : Path.t;
  session : Session.t;
}

let checkouts session =
  let checkouts = Git.checkouts (Context.repo session) in
  Store.read (Context.store session) @@ fun tx ->
  List.map
    (fun ({ head; branch; repo } : Git.checkout) ->
      {
        commit = head;
        review = Option.bind branch (Store.Reviews.live_on_branch tx);
        worktree = Git.root repo;
        session = Context.with_repo session repo;
      })
    checkouts

let has_changes session = Git.has_changes (Context.repo session)

let require_file session commit path =
  ignore (Repository.file session commit path : file_version)

(* What gives the lines of a commit's files, reading each once. *)
let reading_lines session commit =
  let read = Hashtbl.create 16 in
  fun path ->
    match Hashtbl.find_opt read path with
    | Some lines -> lines
    | None -> (
        match Git.file_lines (Context.repo session) commit path with
        | None -> Error.fail (File_not_found (path, commit))
        | Some lines ->
            let lines = Array.of_list lines in
            Hashtbl.add read path lines;
            lines)

(* Asks an index, which counts in UTF-16, about a position counted in
   [encoding]: nothing is at one that isn't in the file. *)
let ask_at ~(encoding : Position_encoding.t) lines ~path position ask =
  let position =
    match encoding with
    | Utf16 -> Some position
    | Utf8 | Utf32 ->
        Position_encoding.convert ~from:encoding ~to_:Utf16 (lines path)
          position
  in
  match position with None -> [] | Some position -> ask position

let location_in ~(encoding : Position_encoding.t) lines commit
    ({ path; range } as location : location) =
  let convert (position : code_position) =
    match
      Position_encoding.convert ~from:Utf16 ~to_:encoding (lines path) position
    with
    | Some position -> position
    | None ->
        Error.fail (Name_outside_file { commit; path; line = position.line })
  in
  match encoding with
  | Utf16 -> location
  | Utf8 | Utf32 ->
      {
        path;
        range = { start = convert range.start; end_ = convert range.end_ };
      }

let locate session commit query ~encoding ~path position =
  require_file session commit path;
  let lines = reading_lines session commit in
  List.map
    (location_in ~encoding lines commit)
    ( ask_at ~encoding lines ~path position @@ fun position ->
      Lookup.locate (Context.stdenv session) (Context.repo session) commit query
        ~path position )

let hover session commit ~encoding ~path position =
  require_file session commit path;
  ask_at ~encoding (reading_lines session commit) ~path position
  @@ fun position ->
  Lookup.hover (Context.stdenv session) (Context.repo session) commit ~path
    position

let names session commit ~path =
  require_file session commit path;
  Lookup.names (Context.stdenv session) (Context.repo session) commit ~path

let changed_path (file : file_diff) =
  match (file.new_, file.old) with
  | Some { path; _ }, _ | None, Some { path; _ } -> path
  | None, None -> failwith "Indexes.changed_path: a file on neither side"

let reading_order session ~from ~to_ =
  let diff = Repository.diff session ~from ~to_ in
  let paths = List.map changed_path diff.files in
  let uses =
    Lookup.uses (Context.stdenv session) (Context.repo session) to_ paths
  in
  Reading_order.sort ~uses paths
