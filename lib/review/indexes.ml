open Model
open Navigation
open Storage
open Types

type command =
  | From_file of index_command_source
  | From_git_config of Index_command.t

let command_line = function
  | From_file { source = _; command } | From_git_config command -> command

let has_command_file cx =
  Path.join (Git.root (Context.repo cx)) Index_command.path
  |> Fs.exists (Eio.Stdenv.fs (Context.stdenv cx))

let command_in_file cx =
  let repo = Context.repo cx in
  Git.config_value ~source:(File Index_command.path) repo Index_command.setting
  |> Option.map (fun command -> From_file { source = Git.root repo; command })

let command_in_git_config cx =
  Git.config_value (Context.repo cx) Index_command.config_setting
  |> Option.map (fun command -> From_git_config command)

let command cx =
  if has_command_file cx then command_in_file cx else command_in_git_config cx

let command_or ~fallback cx =
  command (if has_command_file cx then cx else fallback)

let has_command_at cx commit =
  let repo = Context.repo cx in
  match Git.blob_at repo commit Index_command.path with
  | None -> Option.is_some (command cx)
  | Some blob ->
      Git.config_value ~source:(Blob blob) repo Index_command.setting
      |> Option.is_some

let approved cx command =
  match
    Git.config_value (Context.repo cx) (Index_command.approved_setting command)
  with
  | None -> None
  | Some "y" -> Some true
  | Some "n" -> Some false
  | Some value -> Error.fail (Invalid_index_approval (command, value))

type permission =
  | Allowed
  | Denied of index_command_source
  | Unanswered of index_command_source

let permission cx = function
  | From_git_config _ -> Allowed
  | From_file source -> (
      match approved cx source.command with
      | Some true -> Allowed
      | Some false -> Denied source
      | None -> Unanswered source)

let require_command cx = command cx |> Error.or_fail No_index_command

let command_to_answer cx =
  match require_command cx with
  | From_file { source = _; command } -> command
  | From_git_config command -> Error.fail (Index_command_in_git_config command)

let approve_command cx ~approved =
  let command = command_to_answer cx in
  Git.set_local_config (Context.repo cx)
    (Index_command.approved_setting command)
    (if approved then "y" else "n");
  Log.info (fun m ->
      m
        (if approved then "allowed the index command"
         else "denied the index command")
        [ Log.command command ]);
  command

type setup = { command : Index_command.t; git_config : string }

let suggest_command cx =
  if has_command_file cx then
    Error.fail
      (Index_command_file_exists (command_in_file cx |> Option.map command_line));
  let repo = Context.repo cx in
  let repository =
    let root = Git.root repo in
    Path.file_name root |> Option.value ~default:(Path.to_string root)
  in
  match Git.tracked_files repo |> Index_setup.command ~repository with
  | Some command -> { command; git_config = Index_setup.git_config command }
  | None -> Error.fail (No_projects_found Index_setup.all_markers)

let apply_setup cx ({ command; git_config = _ } : setup) =
  Git.set_local_config (Context.repo cx) Index_command.config_setting command;
  Log.info (fun m -> m "set the index command" [ Log.command command ]);
  From_git_config command

let require_allowed cx command =
  match permission cx command with
  | Allowed -> ()
  | Denied { source = _; command } | Unanswered { source = _; command } ->
      Error.fail (Index_command_not_allowed command)

type indexed = Indexing.indexed = {
  commit : Oid.t;
  files : int;
  occurrences : int;
  errors : index_errors option;
}

let run cx command ~log =
  require_allowed cx command;
  let indexed =
    Indexing.run (Context.stdenv cx) (Context.repo cx) (command_line command)
      ~log
  in
  Log.info (fun m ->
      m "indexed a commit"
        [
          Log.commit indexed.commit;
          Log.files indexed.files;
          Log.occurrences indexed.occurrences;
        ]);
  indexed

let exists cx commit =
  Lookup.is_indexed (Context.stdenv cx) (Context.repo cx) commit

let errors cx commit =
  Lookup.errors (Context.stdenv cx) (Context.repo cx) commit

type checkout = {
  commit : Oid.t;
  review : Review_id.t option;
  worktree : Path.t;
  session : Session.t;
}

let checkouts cx =
  let checkouts = Git.checkouts (Context.repo cx) in
  Context.read cx @@ fun tx ->
  checkouts
  |> List.map @@ fun ({ head; branch; repo } : Git.checkout) ->
     {
       commit = head;
       review = Option.bind branch (Store.Reviews.open_on_branch tx);
       worktree = Git.root repo;
       session = Context.with_repo cx repo;
     }

let in_use cx =
  let checked_out =
    checkouts cx |> List.map (fun (checkout : checkout) -> checkout.commit)
  in
  let reviewed =
    Context.read cx @@ fun tx ->
    Store.Reviews.list tx ~state:`Open Review_order.default ~after:None
      ~limit:None
    |> List.concat_map (fun (review : Store.Reviews.row) ->
        Store.Snapshots.all tx review.id)
    |> List.concat_map (fun (snapshot : snapshot) ->
        [ snapshot.base; snapshot.head ])
  in
  checked_out @ reviewed |> List.sort_uniq Oid.compare

(* What has an index is read before what is in use, so that a commit indexed
   meanwhile is left alone. *)
let delete_unused cx =
  Index_store.with_open (Context.stdenv cx) (Context.repo cx) @@ fun store ->
  let indexed = Index_store.commits store in
  Reviews.sync cx;
  let in_use = in_use cx in
  match
    indexed
    |> List.filter @@ fun commit -> not (List.exists (Oid.equal commit) in_use)
  with
  | [] -> ()
  | unused ->
      Index_store.delete store unused;
      unused
      |> List.iter @@ fun commit ->
         Log.info (fun m -> m "deleted a commit's index" [ Log.commit commit ])

let has_changes cx = Git.has_changes (Context.repo cx)

let require_file cx commit path =
  if not (Lookup.has_file (Context.stdenv cx) (Context.repo cx) commit ~path)
  then ignore (Repository.file cx commit path : file_version)

(* What gives the lines of a commit's files, reading each once. *)
let reading_lines cx commit =
  Fun.memo (module Path) @@ fun path ->
  Git.file_lines (Context.repo cx) commit path
  |> Error.or_fail (File_not_found (path, commit))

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
    Position_encoding.convert ~from:Utf16 ~to_:encoding (lines path) position
    |> Error.or_fail (Name_outside_file { commit; path; line = position.line })
  in
  match encoding with
  | Utf16 -> location
  | Utf8 | Utf32 ->
      {
        path;
        range = { start = convert range.start; end_ = convert range.end_ };
      }

let locate cx commit query ~encoding ~path position =
  require_file cx commit path;
  let lines = reading_lines cx commit in
  let found =
    ask_at ~encoding lines ~path position @@ fun position ->
    Lookup.locate (Context.stdenv cx) (Context.repo cx) commit query ~path
      position
  in
  List.map (location_in ~encoding lines commit) found

let hover cx commit ~encoding ~path position =
  require_file cx commit path;
  ask_at ~encoding (reading_lines cx commit) ~path position @@ fun position ->
  Lookup.hover (Context.stdenv cx) (Context.repo cx) commit ~path position

let names cx commit ~path =
  require_file cx commit path;
  Lookup.names (Context.stdenv cx) (Context.repo cx) commit ~path

let changed_path (file : file_diff) =
  match (file.new_, file.old) with
  | Some { path; _ }, _ | None, Some { path; _ } -> path
  | None, None -> failwith "Indexes.changed_path: a file on neither side"

let reading_order cx ~from ~to_ =
  let diff = Repository.diff cx ~from ~to_ in
  let paths = List.map changed_path diff.files in
  let uses = Lookup.uses (Context.stdenv cx) (Context.repo cx) to_ paths in
  Reading_order.sort ~uses paths
