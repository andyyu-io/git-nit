open Model
open Types

let compare_position (a : code_position) (b : code_position) =
  match Line.compare a.line b.line with
  | 0 -> Col.compare a.character b.character
  | order -> order

let compare_range (a : code_range) (b : code_range) =
  match compare_position a.start b.start with
  | 0 -> compare_position a.end_ b.end_
  | order -> order

let compare_location (a : location) (b : location) =
  match Path.compare a.path b.path with
  | 0 -> compare_range a.range b.range
  | order -> order

let inside (a : code_range) (b : code_range) =
  compare_position a.start b.start >= 0 && compare_position a.end_ b.end_ <= 0

(* The symbols of the innermost occurrences: a name in a wider expression that
   is an occurrence too. One name can be of several symbols, such as a type and
   a value. *)
let innermost (found : Index_store.found list) =
  found
  |> List.filter_map @@ fun (f : Index_store.found) ->
     let has_inner =
       found
       |> List.exists @@ fun (other : Index_store.found) ->
          inside other.at f.at && compare_range other.at f.at <> 0
     in
     if has_inner then None else Some f.id

let locations tx role symbols =
  List.concat_map (fun symbol -> Index_store.locations tx symbol role) symbols

(* An index may know a symbol only by its declaration. *)
let definition tx symbol =
  let defined_by = Index_store.others tx symbol Defined_by in
  match locations tx Definition (symbol :: defined_by) with
  | [] -> Index_store.locations tx symbol Declaration
  | definitions -> definitions

let definitions tx symbols = List.concat_map (definition tx) symbols

let references tx symbols =
  let linked symbol =
    Index_store.others tx symbol Referenced_with
    @ Index_store.related_to tx symbol Referenced_with
  in
  locations tx Reference (symbols @ List.concat_map linked symbols)

let implementations tx symbols =
  symbols
  |> List.concat_map (fun symbol -> Index_store.related_to tx symbol Implements)
  |> definitions tx

let locate_in tx index (query : Symbol_query.t) ~path position =
  let symbols = Index_store.covering tx index ~path position |> innermost in
  let found =
    match query with
    | Definition -> definitions tx symbols
    | Declaration -> locations tx Declaration symbols
    | References -> references tx symbols
    | Implementation -> implementations tx symbols
  in
  List.sort_uniq compare_location found

let is_indexed stdenv repo commit =
  Index_store.with_open stdenv repo @@ fun store ->
  Index_store.read store @@ fun tx ->
  Option.is_some (Index_store.find tx commit)

let has_file stdenv repo commit ~path =
  Index_store.with_open stdenv repo @@ fun store ->
  Index_store.read store @@ fun tx ->
  match Index_store.find tx commit with
  | Some index -> Index_store.has_file tx index ~path
  | None -> false

(* Looks in a commit's index, which it must have. *)
let in_index stdenv repo commit look =
  Index_store.with_open stdenv repo @@ fun store ->
  Index_store.read store @@ fun tx ->
  match Index_store.find tx commit with
  | Some index -> look tx index
  | None -> Error.fail (Commit_not_indexed commit)

let errors stdenv repo commit = in_index stdenv repo commit Index_store.errors

let locate stdenv repo commit query ~path position =
  in_index stdenv repo commit @@ fun tx index ->
  locate_in tx index query ~path position

let hover stdenv repo commit ~path position =
  in_index stdenv repo commit @@ fun tx index ->
  Index_store.covering tx index ~path position
  |> innermost
  |> List.sort_uniq Symbol_id.compare
  |> List.filter_map (Index_store.docs tx)

let uses stdenv repo commit paths =
  in_index stdenv repo commit @@ fun tx index ->
  paths
  |> List.concat_map @@ fun user ->
     Index_store.used_by tx index ~path:user
     |> List.map (fun used : Reading_order.use -> { user; used })

module Range_map = Map.Make (struct
  type t = code_range

  let compare = compare_range
end)

let known_name (range, symbols) : known_name =
  { range; symbols = List.sort_uniq Symbol_id.compare symbols }

(* Every occurrence is a name: a query for its own role finds it. *)
let names stdenv repo commit ~path =
  in_index stdenv repo commit @@ fun tx index ->
  let symbols =
    Index_store.all tx index ~path
    |> List.fold ~init:Range_map.empty @@ fun symbols (f : Index_store.found) ->
       Range_map.add_to_list f.at f.id symbols
  in
  {
    indexed_at = Index_store.created_at index;
    names = Range_map.bindings symbols |> List.map known_name;
  }
