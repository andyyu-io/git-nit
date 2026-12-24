include Stdlib.Fun

let memo (type key) (module Key : Hashtbl.HashedType with type t = key) f =
  let module Table = Hashtbl.Make (Key) in
  let table = Table.create 16 in
  fun key ->
    match Table.find_opt table key with
    | Some value -> value
    | None ->
        let value = f key in
        Table.add table key value;
        value
