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

(* The entry of [directory] that a path below it is in. *)
let entry_in directory path =
  let child = child_towards directory path in
  if not (Path.equal child path) then Directory child
  else
    match Path.file_prefix path with
    | Some prefix when not (Path.equal path Path.(directory / prefix)) ->
        Files_named Path.(directory / prefix)
    | Some _ | None -> File path

(* The entries that each entry uses, where [entry_of] is the one a path is in. *)
let uses_between entry_of uses =
  uses
  |> List.fold_left
       (fun between { user; used } ->
         between
         |> Entry_map.update (entry_of user) (fun others ->
             others
             |> Option.value ~default:Entry_set.empty
             |> Entry_set.add (entry_of used)
             |> Option.some))
       Entry_map.empty

type visited = { seen : Entry_set.t; latest_first : entry list }

let rec visit uses entry visited =
  if Entry_set.mem entry visited.seen then visited
  else
    let used =
      Entry_map.find_opt entry uses |> Option.value ~default:Entry_set.empty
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

(* The paths entry by entry, those of each as [sort_entry] puts them. *)
let by_entry entry_of sort_entry uses paths =
  let entries = paths |> List.map entry_of |> Entry_set.of_list in
  in_order (uses_between entry_of uses) entries
  |> List.concat_map (fun entry ->
      let inside path = Entry.compare (entry_of path) entry = 0 in
      sort_entry entry
        (List.filter (fun { user; used } -> inside user && inside used) uses)
        (List.filter inside paths))

let by_path = by_entry (fun path -> File path) (fun _ _ paths -> paths)

let rec sort_in directory uses paths =
  by_entry (entry_in directory)
    (function
      | Directory path -> sort_in path | Files_named _ | File _ -> by_path)
    uses paths

module Path_set = Set.Make (Path)

let sort ~uses paths =
  let changed = Path_set.of_list paths in
  let is_changed path = Path_set.mem path changed in
  let uses =
    uses
    |> List.filter (fun { user; used } -> is_changed user && is_changed used)
  in
  sort_in Path.here uses paths
