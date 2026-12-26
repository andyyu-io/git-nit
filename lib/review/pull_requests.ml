open Model
open Storage
open Types

let remote repo (pr : Forge.Provider.details) =
  Git.remotes repo
  |> List.find_opt (fun (r : Git.remote) ->
      Forge.Repository_path.is_at ~url:r.url pr.repository)
  |> Error.or_fail (No_remote_for_pull_request pr.pull_request.url)

(* Fails if the branch has commits that never were the pull request's. *)
let require_no_commits repo ~branch ~head n =
  Git.resolve_branch repo branch
  |> Option.iter @@ fun current ->
     let is_ours =
       Option.equal Oid.equal
         (Git.checked_out_pull_request repo n)
         (Some current)
       || Git.is_ancestor repo current ~of_:head
     in
     if not is_ours then Error.fail (Pull_request_branch_has_commits branch)

let require_no_changes repo ~branch =
  Git.checkouts repo
  |> List.iter @@ fun (c : Git.checkout) ->
     if
       Option.equal String.equal c.branch (Some branch)
       && Git.has_changes c.repo
     then Error.fail (Pull_request_worktree_has_changes (Git.root c.repo))

(* Beside the main checkout: under [.git], [ocamllsp] finds only some
   definitions. *)
let worktree repo n =
  let common_dir = Git.common_dir repo in
  let main =
    match (Path.file_name common_dir, Path.parent common_dir) with
    | Some ".git", Some checkout -> checkout
    | (Some _ | None), _ -> common_dir
  in
  Path.of_string (Format.asprintf "%a-worktrees/pr-%d" Path.pp main n)

let branch n = Format.asprintf "pr/%d" n

(* Point the pull request's branch and worktree at its head. *)
let bring_head cx (pr : Forge.Provider.details) ~remote =
  let repo = Context.repo cx in
  let n = pr.pull_request.number in
  let branch = branch n in
  let (module Provider) = Forge.provider pr.pull_request.forge in
  let base : Git.pull_request_base =
    match pr.ended_onto with Some oid -> At oid | None -> Branch pr.base
  in
  let head =
    Git.fetch_pull_request repo n ~remote ~base (Provider.head_ref n)
  in
  require_no_commits repo ~branch ~head n;
  require_no_changes repo ~branch;
  Git.check_out_pull_request repo n ~branch ~worktree:(worktree repo n) head

(* Fetch the commits things were published on. One the remote no longer has
   leaves its threads outdated. *)
let fetch_commits cx (contents : Forge.Provider.contents) ~remote =
  let repo = Context.repo cx in
  contents.threads
  |> List.map (fun (t : Forge.Provider.thread) -> t.commit)
  |> List.sort_uniq Oid.compare
  |> List.filter (fun oid -> not (Git.commit_exists repo oid))
  |> Git.fetch_commits repo ~remote
  |> List.iter @@ fun oid ->
     Log.info (fun m -> m "a commit is gone from the remote" [ Log.head oid ])

let base (pr : Forge.Provider.details) ~remote =
  Format.asprintf "%s/%s" remote pr.base

(* The state a review takes from its pull request. One opened for a pull
   request that was merged or closed already stays open, to be read. *)
let store_state tx rid ~(was : pull_request_state)
    (contents : Forge.Provider.contents) =
  match (contents.state, was) with
  | ((`Open | `Approved) as state), _ -> Store.Reviews.set_state tx rid state
  | `Closed _, (`Merged | `Closed) -> ()
  | `Closed closure, `Open ->
      if Option.is_none (Store.Authors.kind tx closure.by.name) then
        Store.Authors.insert tx closure.by;
      Store.Reviews.close tx rid closure;
      Store.Events.insert tx rid Review_closed ~author:closure.by.name
        ~occurred_at:closure.at

(* Whether a forge said anything else the last time it was asked. *)
let is_news tx rid (module Provider : Forge.Provider.S) json =
  Store.Mirrors.find tx rid ~format:Provider.format
  |> Option.equal String.equal (Some (Yojson.Safe.to_string json))
  |> not

let clear_published tx rid (d : Store.Forge_drafts.row) =
  Store.Drafts.clear_written tx rid ~author:d.author ~until:d.started_at;
  Store.Forge_drafts.delete tx rid ~author:d.author

(* Clear what was drafted here of each draft that turns out published. *)
let settle_drafts tx rid (contents : Forge.Provider.contents) =
  Store.Forge_drafts.all tx rid
  |> List.filter (fun (d : Store.Forge_drafts.row) ->
      contents.reviews
      |> List.exists @@ fun (r : Forge.Provider.review) ->
         String.equal r.id d.forge_id)
  |> List.iter (clear_published tx rid)

let store_news tx (review : Store.Reviews.row) (pull_request : pull_request)
    json (contents : Forge.Provider.contents) ~remote =
  let rid = review.id in
  let pr = contents.details in
  let (module Provider) = Forge.provider pull_request.forge in
  let now = Time.now () in
  Store.Reviews.set_pull_request tx rid ~title:pr.title ~body:pr.body
    ~base:(base pr ~remote) pr.pull_request.state;
  Store.Mirrors.set tx rid ~format:Provider.format
    (Yojson.Safe.to_string json)
    ~synced_at:now;
  contents.threads
  |> List.map (fun (t : Forge.Provider.thread) -> t.id)
  |> Store.Mirrored_threads.number tx rid;
  Store.Events.insert tx rid Mirror_synced ~author:pr.author.name
    ~occurred_at:now;
  store_state tx rid ~was:pull_request.state contents

(* The review is read again in the transaction, as someone may have closed it
   while the forge was asked: then it stays as it was. *)
let store cx rid json (contents : Forge.Provider.contents) ~remote =
  let pr = contents.details in
  let changed =
    Context.act (Context.with_actor cx pr.author) @@ fun tx ->
    settle_drafts tx rid contents;
    match Store.Reviews.find tx rid |> Option.get with
    | { state = `Open | `Approved; pull_request = Some pull_request; _ } as
      review ->
        let changed = is_news tx rid (Forge.provider pull_request.forge) json in
        if changed then store_news tx review pull_request json contents ~remote;
        changed
    | { state = `Closed _; _ } | { pull_request = None; _ } -> false
  in
  if changed then
    Log.info (fun m ->
        m "read changes from the forge" (Context.done_to rid cx []))

(* For all the pages of a large pull request; a small one takes one or two. *)
let forge_seconds = 120

let fetch cx forge n =
  let (module Provider) = Forge.provider forge in
  let proc = Eio.Stdenv.process_mgr (Context.stdenv cx) in
  match
    Eio.Time.with_timeout (Context.clock cx) (float_of_int forge_seconds)
    @@ fun () -> Ok (Provider.fetch proc ~dir:(Git.root (Context.repo cx)) n)
  with
  | Ok json -> json
  | Error `Timeout -> Error.fail (Forge_timed_out forge_seconds)

let contents forge json =
  let (module Provider) = Forge.provider forge in
  Provider.contents json

let review_of cx (pr : Forge.Provider.details) ~remote =
  let branch = branch pr.pull_request.number in
  match Context.read cx (fun tx -> Store.Reviews.live_on_branch tx branch) with
  | Some rid ->
      let review = Stored_review.refresh cx rid in
      if Option.is_none review.pull_request then
        Error.fail (Open_review_exists (branch, rid));
      Stored_review.record_if_retargeted cx rid;
      rid
  | None ->
      let opened =
        Reviews.request
          (Context.with_actor cx pr.author)
          ~head:branch ~title:pr.title ~body:pr.body ~base:(base pr ~remote)
          ~pull_request:pr.pull_request ()
      in
      opened.id

let check_out cx forge json =
  let contents = contents forge json in
  let pr = contents.details in
  let remote = (remote (Context.repo cx) pr).name in
  bring_head cx pr ~remote;
  fetch_commits cx contents ~remote;
  let rid = review_of cx pr ~remote in
  store cx rid json contents ~remote;
  Snapshot.review_view cx rid

let open_ cx forge n = fetch cx forge n |> check_out cx forge

(* Bring a review up to date; what kept its worktree from the new head, if
   anything did. *)
let try_update cx rid forge json =
  let contents = contents forge json in
  let pr = contents.details in
  let repo = Context.repo cx in
  let remote = (remote repo pr).name in
  let is_retargeted =
    not (String.equal (Stored_review.find cx rid).base (base pr ~remote))
  in
  let is_behind =
    is_retargeted
    || not
         (Option.equal Oid.equal
            (Git.checked_out_pull_request repo pr.pull_request.number)
            (Some pr.head))
  in
  if Context.read cx (fun tx -> is_news tx rid (Forge.provider forge) json) then
    fetch_commits cx contents ~remote;
  let head =
    match if is_behind then bring_head cx pr ~remote with
    | () -> Ok ()
    | exception Error.Error e -> Error e
  in
  (* Before the review can close, which ends its patchsets. *)
  if is_retargeted then Stored_review.record_if_retargeted cx rid
  else ignore (Stored_review.refresh cx rid : Store.Reviews.row);
  store cx rid json contents ~remote;
  head

let update cx rid forge json =
  match try_update cx rid forge json with
  | Ok () -> ()
  | Error e -> Error.fail e

let ask cx rid =
  match Stored_review.find cx rid with
  | { pull_request = Some { forge; number; _ }; _ } ->
      (forge, fetch cx forge number)
  | { pull_request = None; _ } ->
      invalid_arg "Pull_requests.ask: not a review of a pull request"

let sync cx rid =
  let forge, json = ask cx rid in
  update cx rid forge json

let sync_published cx rid =
  let forge, json = ask cx rid in
  match try_update cx rid forge json with
  | Ok () -> ()
  | Error e ->
      Log.info (fun m ->
          m
            (Format.asprintf "left the worktree as it was: %s" (Error.message e))
            (Context.done_to rid cx []))

let live cx =
  Context.read cx (fun tx -> Store.Reviews.list tx None)
  |> List.filter_map @@ fun (review : Store.Reviews.row) ->
     match (review.state, review.pull_request) with
     | (`Open | `Approved), Some _ -> Some review.id
     | `Closed _, _ | _, None -> None
