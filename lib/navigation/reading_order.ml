open Model.Types

type use = { user : Path.t; used : Path.t }

(* What is put in order in a directory, by its name there. *)
type entry =
  | Directory of string
  | Files_named of string
      (** The files with this name up to the first dot, unless the dot starts
          it. *)
  | File of string

module Entry = struct
  type t = entry

  (* Entries sort as git sorts the paths in them. *)
  let key = function
    | Directory name -> Format.asprintf "%s/" name
    | Files_named name -> Format.asprintf "%s." name
    | File name -> name

  let compare a b = String.compare (key a) (key b)
end

module Entry_map = Map.Make (Entry)
module Entry_set = Set.Make (Entry)

let same_name name =
  match String.index_from_opt name 1 '.' with
  | Some dot -> Files_named (String.sub name 0 dot)
  | None -> File name

(* The entry of [directory] that a file below it is in. *)
let entry_in directory path =
  match
    Option.map Path.components (Path.strip_prefix ~prefix:directory path)
  with
  | Some [ name ] -> same_name name
  | Some (name :: _ :: _) -> Directory name
  | Some [] | None ->
      Format.kasprintf invalid_arg "Reading_order: %a isn't in %a" Path.pp path
        Path.pp directory

(* The entries that each entry uses, where [entry_of] is the one a file is in. *)
let uses_between entry_of uses =
  List.fold_left
    (fun between { user; used } ->
      Entry_map.update (entry_of user)
        (fun others ->
          Some
            (Entry_set.add (entry_of used)
               (Option.value others ~default:Entry_set.empty)))
        between)
    Entry_map.empty uses

type visited = { seen : Entry_set.t; latest_first : entry list }

let rec visit uses entry visited =
  if Entry_set.mem entry visited.seen then visited
  else
    let used =
      Option.value (Entry_map.find_opt entry uses) ~default:Entry_set.empty
    in
    let before =
      Entry_set.fold (visit uses) used
        { visited with seen = Entry_set.add entry visited.seen }
    in
    { before with latest_first = entry :: before.latest_first }

let in_order uses entries =
  let visited =
    Entry_set.fold (visit uses) entries
      { seen = Entry_set.empty; latest_first = [] }
  in
  List.rev visited.latest_first

(* The files entry by entry, those of each as [sort_entry] puts them. *)
let by_entry entry_of sort_entry uses files =
  let entries = Entry_set.of_list (List.map entry_of files) in
  List.concat_map
    (fun entry ->
      let inside file = Entry.compare (entry_of file) entry = 0 in
      sort_entry entry
        (List.filter (fun { user; used } -> inside user && inside used) uses)
        (List.filter inside files))
    (in_order (uses_between entry_of uses) entries)

let by_file =
  by_entry (fun file -> File (Path.to_string file)) (fun _ _ file -> file)

let rec sort_in directory uses files =
  by_entry (entry_in directory)
    (function
      | Directory name -> sort_in Path.(directory / name)
      | Files_named _ | File _ -> by_file)
    uses files

module Path_set = Set.Make (Path)

let sort ~uses files =
  let changed = Path_set.of_list files in
  let is_changed file = Path_set.mem file changed in
  let uses =
    List.filter (fun { user; used } -> is_changed user && is_changed used) uses
  in
  sort_in Path.here uses files
