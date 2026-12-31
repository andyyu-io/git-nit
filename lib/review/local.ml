open Model
open Storage
open Types

let thread states (t : Store.Threads.row) : Published.thread =
  let latest =
    states |> Store.State_changes.in_thread t.n |> Views.latest_change
  in
  {
    n = t.n;
    made_on = Patchset t.patchset;
    path = t.path;
    side = t.side;
    lines = { first = t.first; last = t.last };
    quoted = t.quoted;
    created_by = t.created_by;
    created_at = t.created_at;
    state = (match latest with Some change -> change.state | None -> `Open);
    addressed_in =
      (match latest with
      | Some { state = `Addressed; patchset; _ } -> Some patchset
      | Some { state = `Open | `Resolved; _ } | None -> None);
    moves = By_role;
  }

let batch (b : Store.Batches.row) : Published.batch =
  {
    n = b.n;
    author = b.author;
    verdict = b.verdict;
    dismissed = false;
    made_on = Some (Patchset b.patchset);
    writer = By_name;
    submitted_at = b.submitted_at;
  }

let read tx (review : Store.Reviews.row) : Published.contents =
  let states = Store.State_changes.all tx review.id in
  {
    threads = Store.Threads.all tx review.id |> List.map (thread states);
    comments = Store.Comments.all tx review.id;
    states;
    batches = Store.Batches.all tx review.id |> List.map batch;
    review_comments = Store.Review_comments.all tx review.id;
    verdicts = By_role;
  }

(* Applying a submitted draft entry: each writes into batch [bn]. *)

type applying = {
  tx : Store.tx;
  rid : Review_id.t;
  author : author;
  bn : Batch_no.t;
  submitted_at : Time.t;
      (** When the batch was submitted: what everything in it is dated. *)
}

let post a tn ~body ~suggestion =
  Store.Comments.insert a.tx a.rid tn ~author:a.author.name ~body ~suggestion
    ~batch:a.bn ~created_at:a.submitted_at

let apply_start_thread a (e : Store.Drafts.row) (s : Store.Drafts.start) =
  let t = s.thread in
  let tn = Store.Threads.next_no a.tx a.rid in
  Store.Threads.insert a.tx a.rid
    {
      n = tn;
      patchset = e.patchset;
      path = t.path;
      side = t.side;
      first = t.lines.first;
      last = t.lines.last;
      quoted = s.quoted;
      created_by = a.author;
      created_at = a.submitted_at;
    };
  post a tn ~body:t.body ~suggestion:t.suggestion

let conflict a (e : Store.Drafts.row) (c : state_change) ~found :
    conflicting_change =
  match Store.State_changes.latest a.tx a.rid c.thread with
  | Some latest ->
      {
        entry = e.id;
        thread = c.thread;
        wanted = c.state;
        found;
        conflicted_with = latest.author;
      }
  | None ->
      Format.kasprintf failwith
        "a state change on thread %a conflicts, but the thread has never \
         changed"
        Thread_no.pp c.thread

let apply_set_state a (e : Store.Drafts.row) (c : state_change) :
    conflicting_change option =
  let found = Store.State_changes.current a.tx a.rid c.thread in
  let conflict =
    match Rules.transition ~from:found ~to_:c.state with
    | Allowed ->
        Store.State_changes.insert a.tx a.rid c.thread ~author:a.author.name
          ~state:c.state ~patchset:e.patchset ~batch:a.bn
          ~changed_at:a.submitted_at;
        None
    | Already_there -> None
    | Not_allowed -> Some (conflict a e c ~found)
  in
  c.body |> Option.iter (fun body -> post a c.thread ~body ~suggestion:None);
  conflict

let apply_entry a (e : Store.Drafts.row) =
  match e.action with
  | `Start_thread s ->
      apply_start_thread a e s;
      None
  | `Reply r ->
      post a r.thread ~body:r.body ~suggestion:r.suggestion;
      None
  | `Set_state c -> apply_set_state a e c

let comment_on_review a body =
  Store.Review_comments.insert a.tx a.rid
    {
      n = Store.Review_comments.next_no a.tx a.rid;
      author = a.author;
      body;
      batch = Some a.bn;
      created_at = a.submitted_at;
    }

let publish cx (review : Store.Reviews.row) verdict ~body ~patchset =
  let rid = review.id in
  let author = Context.actor cx in
  let submitted_at = Time.now () in
  Context.act cx @@ fun tx ->
  let entries = Store.Drafts.list tx rid ~author:author.name in
  Rules.require_submittable rid ~entries:(List.length entries) ~body verdict;
  let bn = Store.Batches.next_no tx rid in
  Store.Batches.insert tx rid
    { n = bn; author; verdict; patchset; submitted_at };
  let a = { tx; rid; author; bn; submitted_at } in
  Option.iter (comment_on_review a) body;
  let conflicts = List.filter_map (apply_entry a) entries in
  Store.Drafts.clear tx rid ~author:author.name;
  Store.Reviews.update tx ?state:(Rules.verdict_state verdict) rid;
  Store.Events.insert tx rid (Batch_published bn) ~author:author.name
    ~occurred_at:submitted_at;
  ({ batch = Some bn; entries = List.length entries; conflicts; failures = [] }
    : Published.outcome)

let comment cx (review : Store.Reviews.row) ~body =
  let created_at = Time.now () in
  Context.act cx @@ fun tx ->
  let comment : review_comment =
    {
      n = Store.Review_comments.next_no tx review.id;
      author = Context.actor cx;
      body;
      batch = None;
      created_at;
    }
  in
  Store.Review_comments.insert tx review.id comment;
  Store.Events.insert tx review.id (Review_comment_published comment.n)
    ~author:comment.author.name ~occurred_at:created_at;
  comment
