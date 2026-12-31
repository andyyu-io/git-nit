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
    made_on = Option.map (fun oid -> Published.Commit oid) r.commit;
    writer = (if r.is_viewers then Viewer else Someone_else);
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
    moves =
      Only
        (match (t.can_change, t.is_resolved) with
        | false, (true | false) -> []
        | true, true -> [ `Open ]
        | true, false -> [ `Resolved ]);
  }

let batch_of batches (c : Forge.Provider.comment) =
  batches
  |> List.find_map (fun (n, (r : Forge.Provider.review)) ->
      if Forge_review_id.equal c.review r.id then Some n else None)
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

let review_comments batches =
  batches
  |> List.filter_map (fun (batch, (r : Forge.Provider.review)) ->
      r.body |> Option.map @@ fun body -> (batch, r, body))
  |> numbered Review_comment_no.of_int
  |> List.map
     @@ fun (n, (batch, (r : Forge.Provider.review), body)) : review_comment ->
     {
       n;
       author = r.author;
       body;
       batch = Some batch;
       created_at = r.submitted_at;
     }

let number (numbers : Store.Mirrored_threads.row list) id =
  match
    List.find_opt
      (fun (r : Store.Mirrored_threads.row) ->
        Forge_thread_id.equal r.forge_id id)
      numbers
  with
  | Some r -> r.n
  | None ->
      Format.kasprintf failwith "the forge's thread %a has no number"
        Forge_thread_id.pp id

let contents numbers (c : Forge.Provider.contents) : Published.contents =
  let batches = numbered Batch_no.of_int c.reviews in
  let threads =
    c.threads
    |> List.map (fun (t : Forge.Provider.thread) -> (number numbers t.id, t))
  in
  {
    threads = List.map thread threads;
    comments = List.concat_map (comments batches) threads;
    states = [];
    batches = List.map batch batches;
    review_comments = review_comments batches;
    verdicts = Only c.verdicts;
  }

let last_read tx rid forge =
  let (module Provider) = Forge.provider forge in
  Store.Mirrors.find tx rid ~format:Provider.format
  |> Option.map @@ fun json -> Yojson.Safe.from_string json |> Provider.contents

let nothing : Published.contents =
  {
    threads = [];
    comments = [];
    states = [];
    batches = [];
    review_comments = [];
    verdicts = Only [];
  }

let read tx (review : Store.Reviews.row) =
  match review.pull_request with
  | Some { forge; _ } ->
      last_read tx review.id forge
      |> Option.fold ~none:nothing
           ~some:(contents (Store.Mirrored_threads.all tx review.id))
  | None -> invalid_arg "Mirror.read: not a review of a pull request"

let batch_no tx (review : Store.Reviews.row) id =
  Option.bind review.pull_request @@ fun { forge; _ } ->
  Option.bind (last_read tx review.id forge) @@ fun contents ->
  contents.reviews |> numbered Batch_no.of_int
  |> List.find_map @@ fun (n, (r : Forge.Provider.review)) ->
     if Forge_review_id.equal r.id id then Some n else None

let forge_threads tx rid =
  Store.Mirrored_threads.all tx rid
  |> List.map @@ fun (r : Store.Mirrored_threads.row) -> (r.n, r.forge_id)
