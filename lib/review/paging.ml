type 'a t = { items : 'a list; last : 'a option }

let with_one_more = Option.map (fun limit -> limit + 1)

let first limit xs =
  match limit with
  | Some limit when List.compare_length_with xs limit > 0 ->
      let items = List.take limit xs in
      { items; last = List.last_opt items }
  | Some _ | None -> { items = xs; last = None }
