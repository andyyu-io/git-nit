open Model
open Storage
open Types

let latest_in tx rid : patchset =
  match List.rev (Store.Patchsets.all tx rid) with
  | r :: _ -> r
  | [] ->
      Format.kasprintf failwith "review %a has no patchsets" Review_id.pp rid

let latest_patchset session rid =
  Store.read (Context.store session) (fun tx -> latest_in tx rid)

let find session rid =
  match
    Store.read (Context.store session) (fun tx -> Store.Reviews.find tx rid)
  with
  | Some r -> r
  | None -> Error.fail (Review_not_found rid)

let next_patchset_no n = Patchset_no.of_int (Patchset_no.to_int n + 1)

(* Record [head] as the review's next patchset, unless another process has. *)
let record_patchset session (review : Store.Reviews.row) head =
  let base = Git.merge_base (Context.repo session) ~base:review.base head in
  let seen_at = Time.now () in
  let recorded =
    Store.write (Context.store session) (fun tx ->
        let current = latest_in tx review.id in
        if Oid.equal current.head head then None
        else begin
          let next : patchset =
            { n = next_patchset_no current.n; base; head; seen_at }
          in
          Store.Patchsets.insert tx review.id next;
          Store.Events.insert tx review.id (Patchset_published next.n)
            ~author:review.author.name ~occurred_at:seen_at;
          Some next
        end)
  in
  Option.iter
    (fun (next : patchset) ->
      Log.info @@ fun m ->
      m "recorded a new patchset"
        ~tags:
          Logs.Tag.(
            empty |> add Log.review review.id
            |> add Log.branch review.branch
            |> add Log.patchset next.n |> add Log.head head))
    recorded;
  Option.is_some recorded

let sync session (review : Store.Reviews.row) =
  match review.state with
  | `Closed _ -> false
  | `Open | `Approved -> (
      match Git.resolve_branch (Context.repo session) review.branch with
      | None -> false
      | Some head when Oid.equal head (latest_patchset session review.id).head
        ->
          false
      | Some head -> record_patchset session review head)

let synced session rid =
  let review = find session rid in
  ignore (sync session review);
  review
