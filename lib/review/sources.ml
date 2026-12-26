open Storage

let of_review (review : Store.Reviews.row) : (module Published.S) =
  match review.pull_request with
  | None -> (module Local)
  | Some _ -> (module Mirror)
