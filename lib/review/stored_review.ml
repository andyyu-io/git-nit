open Model
open Storage
open Types

let latest_in tx rid = Store.Patchsets.all tx rid |> Patchset.latest
let latest_patchset cx rid = Context.read cx (fun tx -> latest_in tx rid)

let find cx rid =
  Context.read cx (fun tx -> Store.Reviews.find tx rid)
  |> Error.or_fail (Review_not_found rid)

let require cx rid = ignore (find cx rid : Store.Reviews.row)
let next_patchset_no n = Patchset_no.of_int (Patchset_no.to_int n + 1)

let fork cx ~base ~(pull_request : pull_request option) head =
  let repo = Context.repo cx in
  match pull_request with
  | Some { number; _ } -> Git.pull_request_merge_base repo number head
  | None -> Git.merge_base repo ~base head

type moved = Head | Head_or_base

(* Record [head] as the review's next patchset, unless another process has. *)
let record_patchset cx (review : Store.Reviews.row) head ~if_moved =
  let base = fork cx ~base:review.base ~pull_request:review.pull_request head in
  let seen_at = Time.now () in
  let recorded =
    Context.write cx @@ fun tx ->
    let current = latest_in tx review.id in
    let is_recorded =
      Oid.equal current.head head
      &&
      match if_moved with
      | Head -> true
      | Head_or_base -> Oid.equal current.base base
    in
    if is_recorded then None
    else begin
      let next : patchset =
        { n = next_patchset_no current.n; base; head; seen_at }
      in
      Store.Patchsets.insert tx review.id next;
      Store.Events.insert tx review.id (Patchset_published next.n)
        ~author:review.author.name ~occurred_at:seen_at;
      Some next
    end
  in
  recorded
  |> Option.iter (fun (next : patchset) ->
      Log.info @@ fun m ->
      m "recorded a new patchset"
        [
          Log.review review.id;
          Log.branch review.branch;
          Log.patchset next.n;
          Log.head head;
        ]);
  Option.is_some recorded

let record_if_moved cx (review : Store.Reviews.row) =
  match review.state with
  | `Closed _ -> false
  | `Open | `Approved -> (
      match Git.resolve_branch (Context.repo cx) review.branch with
      | None -> false
      | Some head when Oid.equal head (latest_patchset cx review.id).head ->
          false
      | Some head -> record_patchset cx review head ~if_moved:Head)

let record_if_retargeted cx rid =
  let review = find cx rid in
  match (review.state, Git.resolve_branch (Context.repo cx) review.branch) with
  | `Closed _, _ | _, None -> ()
  | (`Open | `Approved), Some head ->
      ignore (record_patchset cx review head ~if_moved:Head_or_base : bool)

let refresh cx rid =
  let review = find cx rid in
  ignore (record_if_moved cx review : bool);
  review
