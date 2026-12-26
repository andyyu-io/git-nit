open Model
open Storage

let read _ _ : Published.contents =
  { threads = []; comments = []; states = []; batches = [] }

let publish _ (review : Store.Reviews.row) _ ~body:_ ~patchset:_ =
  Error.fail (Pull_request_read_only review.id)
