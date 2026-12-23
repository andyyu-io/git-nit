module String_map = Map.Make (String)
module String_set = Set.Make (String)

type use = { user : string; used : string }

(* What is directly in [directory] on the way to [path]: a directory, which ends
   in a slash, or the files of one name, which ends in its first dot unless
   that starts it. So entries sort as git sorts paths. *)
let entry_in directory path =
  let start = String.length directory in
  let up_to last = String.sub path 0 (last + 1) in
  match String.index_from_opt path start '/' with
  | Some slash -> up_to slash
  | None -> (
      match String.index_from_opt path (start + 1) '.' with
      | Some dot -> up_to dot
      | None -> path)

let is_directory entry = String.ends_with ~suffix:"/" entry

(* The entries that each entry uses, where [entry_of] is the one a file is in. *)
let uses_between entry_of uses =
  List.fold_left
    (fun between { user; used } ->
      String_map.update (entry_of user)
        (fun others ->
          Some
            (String_set.add (entry_of used)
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

let entries_in_order entry_of uses files =
  in_order
    (uses_between entry_of uses)
    (String_set.of_list (List.map entry_of files))

let rec sort_in directory uses files =
  let entry_of = entry_in directory in
  List.concat_map
    (fun entry ->
      let inside file = String.equal (entry_of file) entry in
      let files = List.filter inside files in
      let uses =
        List.filter (fun { user; used } -> inside user && inside used) uses
      in
      if is_directory entry then sort_in entry uses files
      else entries_in_order Fun.id uses files)
    (entries_in_order entry_of uses files)

let sort ~uses files =
  let changed = String_set.of_list files in
  let is_changed file = String_set.mem file changed in
  let uses =
    List.filter (fun { user; used } -> is_changed user && is_changed used) uses
  in
  sort_in "" uses files
