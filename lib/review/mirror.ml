open Model
open Storage
open Types

let numbered of_int items =
  List.mapi (fun i item -> (of_int (i + 1), item)) items

let batch (n, (r : Forge.Provider.review)) : Published.batch =
  let verdict, dismissed =
    match r.verdict with
    | Given verdict -> (verdict, false)
    | Dismissed -> (`Comment, true)
  in
  {
    n;
    author = r.author;
    verdict;
    dismissed;
    body = r.body;
    made_on = Option.map (fun oid -> Published.Commit oid) r.commit;
    submitted_at = r.submitted_at;
  }

let thread (n, (t : Forge.Provider.thread)) : Published.thread =
  {
    n;
    made_on = Commit t.commit;
    path = t.path;
    side = t.side;
    lines = t.lines;
    quoted = t.quoted;
    created_by = t.first.author;
    created_at = t.first.created_at;
    state = (if t.is_resolved then `Resolved else `Open);
    addressed_in = None;
  }

let batch_of batches (c : Forge.Provider.comment) =
  batches
  |> List.find_map (fun (n, (r : Forge.Provider.review)) ->
      if String.equal c.review r.id then Some n else None)
  |> function
  | Some n -> n
  | None ->
      Format.kasprintf failwith "comment %a is in no review" Comment_id.pp c.id

let comments batches (n, (t : Forge.Provider.thread)) =
  t.first :: t.replies
  |> List.map @@ fun (c : Forge.Provider.comment) : Store.Comments.row ->
     {
       id = c.id;
       thread = n;
       author = c.author;
       body = c.body;
       suggestion = None;
       batch = batch_of batches c;
       created_at = c.created_at;
     }

let contents (c : Forge.Provider.contents) : Published.contents =
  let batches = numbered Batch_no.of_int c.reviews in
  let threads = numbered Thread_no.of_int c.threads in
  {
    threads = List.map thread threads;
    comments = List.concat_map (comments batches) threads;
    states = [];
    batches = List.map batch batches;
  }

let last_read tx rid forge =
  let (module Provider) = Forge.provider forge in
  Store.Mirrors.find tx rid ~format:Provider.format
  |> Option.map @@ fun json -> Yojson.Safe.from_string json |> Provider.contents

let nothing : Published.contents =
  { threads = []; comments = []; states = []; batches = [] }

let read tx (review : Store.Reviews.row) =
  match review.pull_request with
  | Some { forge; _ } ->
      last_read tx review.id forge |> Option.fold ~none:nothing ~some:contents
  | None -> invalid_arg "Mirror.read: not a review of a pull request"

let publish _ (review : Store.Reviews.row) _ ~body:_ ~patchset:_ =
  Error.fail (Pull_request_read_only review.id)
