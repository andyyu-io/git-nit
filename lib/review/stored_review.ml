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

(* The branch the review's next patchset compares with: its base, or the default
   one if that branch is gone. *)
let next_base cx (review : Store.Reviews.row) =
  match Git.resolve_branch (Context.repo cx) review.base with
  | Some _ -> review.base
  | None -> Repository.default_base cx

(* Where [head] forked from [base], or [None] if there is nothing to compare it
   with. *)
let fork_from cx (review : Store.Reviews.row) ~base head =
  match Git.merge_base (Context.repo cx) ~base head with
  | fork -> Some fork
  | exception
      (Error.Error (Branch_not_found _ | No_merge_base _) as nothing_to_compare)
    ->
      Log.warn (fun m ->
          m "couldn't record a new patchset"
            [
              Log.review review.id;
              Log.branch review.branch;
              Log.base base;
              Log.head head;
              Logging.error nothing_to_compare;
            ]);
      None

(* Whether a patchset of [head] compared with [base_name] would differ from
   [latest]. *)
let differs (latest : patchset) ~base_name head =
  not (Oid.equal latest.head head && String.equal latest.base_branch base_name)

(* Record [head], which forked from [base_name] at [base], as the review's next
   patchset, unless another process has. *)
let record_patchset cx (review : Store.Reviews.row) ~base_name ~base head =
  let seen_at = Time.now () in
  let recorded =
    Context.write cx @@ fun tx ->
    let current = latest_in tx review.id in
    if not (differs current ~base_name head) then None
    else begin
      let next : patchset =
        {
          n = next_patchset_no current.n;
          base_branch = base_name;
          base;
          head;
          seen_at;
        }
      in
      if not (String.equal base_name review.base) then
        Store.Reviews.update tx ~base:base_name review.id;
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
          Log.base base_name;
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
      | Some head -> (
          let base_name = next_base cx review in
          if not (differs (latest_patchset cx review.id) ~base_name head) then
            false
          else
            match fork_from cx review ~base:base_name head with
            | Some base -> record_patchset cx review ~base_name ~base head
            | None -> false))

let refresh cx rid =
  ignore (record_if_moved cx (find cx rid) : bool);
  find cx rid
