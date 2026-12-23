module String_map = Map.Make (String)
module String_set = Set.Make (String)

type use = { user : string; used : string }

(* What is directly in [directory] on the way to [path]: the file itself, or a
   directory, which ends in a slash. So entries sort as git sorts paths. *)
let entry_in directory path =
  match String.index_from_opt path (String.length directory) '/' with
  | Some slash -> String.sub path 0 (slash + 1)
  | None -> path

let is_directory entry = String.ends_with ~suffix:"/" entry

(* The entries of [directory] that each of them uses. *)
let uses_between directory uses =
  List.fold_left
    (fun between { user; used } ->
      let user = entry_in directory user and used = entry_in directory used in
      String_map.update user
        (fun others ->
          Some
            (String_set.add used
               (Option.value others ~default:String_set.empty)))
        between)
    String_map.empty uses

type visited = { seen : String_set.t; latest_first : string list }

let rec visit uses entry visited =
  if String_set.mem entry visited.seen then visited
  else
    let used =
      Option.value (String_map.find_opt entry uses) ~default:String_set.empty
    in
    let before =
      String_set.fold (visit uses) used
        { visited with seen = String_set.add entry visited.seen }
    in
    { before with latest_first = entry :: before.latest_first }

let in_order uses entries =
  let visited =
    String_set.fold (visit uses) entries
      { seen = String_set.empty; latest_first = [] }
  in
  List.rev visited.latest_first

let rec sort_in directory uses files =
  let entries = String_set.of_list (List.map (entry_in directory) files) in
  List.concat_map
    (fun entry ->
      if is_directory entry then
        let inside = String.starts_with ~prefix:entry in
        sort_in entry
          (List.filter (fun { user; used } -> inside user && inside used) uses)
          (List.filter inside files)
      else [ entry ])
    (in_order (uses_between directory uses) entries)

let sort ~uses files =
  let changed = String_set.of_list files in
  let is_changed file = String_set.mem file changed in
  let uses =
    List.filter (fun { user; used } -> is_changed user && is_changed used) uses
  in
  sort_in "" uses files
