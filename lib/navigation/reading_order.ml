type use = { user : Path.t; used : Path.t }

(* What is put in order in a directory. *)
type entry =
  | Directory of Path.t
  | Files_named of Path.t
      (** The files whose paths are this one and then a dot: [lib/a.ml] and
          [lib/a.mli] for [lib/a]. *)
  | File of Path.t

module Entry = struct
  type t = entry

  (* Entries sort as git sorts the paths in them. *)
  let key = function
    | Directory path -> Format.asprintf "%a/" Path.pp path
    | Files_named path -> Format.asprintf "%a." Path.pp path
    | File path -> Path.to_string path

  let compare a b = String.compare (key a) (key b)
end

module Entry_map = Map.Make (Entry)
module Entry_set = Set.Make (Entry)

(* The path directly in [directory] that leads to [path], or is it. *)
let rec child_towards directory path =
  match Path.parent path with
  | Some parent when Path.equal parent directory -> path
  | Some parent -> child_towards directory parent
  | None ->
      Format.kasprintf invalid_arg "Reading_order: a path isn't in %a" Path.pp
        directory

(* The entry of [directory] that a file below it is in. *)
let entry_in directory file =
  let child = child_towards directory file in
  if not (Path.equal child file) then Directory child
  else
    match Path.file_prefix file with
    | Some prefix when not (Path.equal file Path.(directory / prefix)) ->
        Files_named Path.(directory / prefix)
    | Some _ | None -> File file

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

let by_file = by_entry (fun file -> File file) (fun _ _ file -> file)

let rec sort_in directory uses files =
  by_entry (entry_in directory)
    (function
      | Directory path -> sort_in path | Files_named _ | File _ -> by_file)
    uses files

module Path_set = Set.Make (Path)

let sort ~uses files =
  let changed = Path_set.of_list files in
  let is_changed file = Path_set.mem file changed in
  let uses =
    List.filter (fun { user; used } -> is_changed user && is_changed used) uses
  in
  sort_in Path.here uses files
