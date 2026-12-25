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

let update cx rid (pr : Forge.Provider.details) ~base =
  let review = Stored_review.find cx rid in
  if Option.is_none review.pull_request then
    Error.fail (Open_review_exists (review.branch, rid));
  Context.act cx (fun tx ->
      Store.Reviews.set_details tx rid ~title:pr.title ~body:pr.body ~base);
  ignore (Stored_review.refresh cx rid : Store.Reviews.row);
  Log.info (fun m -> m "updated a pull request" (Context.done_to rid cx []));
  Snapshot.review_view cx rid

let check_out cx (pr : Forge.Provider.details) =
  let repo = Context.repo cx in
  let n = pr.pull_request.number in
  let branch = Format.asprintf "pr/%d" n in
  let remote = (remote repo pr).name in
  let (module Provider) = Forge.provider pr.pull_request.forge in
  let head =
    Git.fetch_with_base repo ~remote ~base:pr.base (Provider.head_ref n)
  in
  require_no_commits repo ~branch ~head n;
  require_no_changes repo ~branch;
  Git.check_out_pull_request repo n ~branch ~worktree:(worktree repo n) head;
  let base = Format.asprintf "%s/%s" remote pr.base in
  let cx = Context.with_actor cx pr.author in
  match Context.read cx (fun tx -> Store.Reviews.live_on_branch tx branch) with
  | Some rid -> update cx rid pr ~base
  | None ->
      Reviews.request cx ~head:branch ~title:pr.title ~body:pr.body ~base
        ~pull_request:pr.pull_request ()

let open_ cx forge n =
  let (module Provider) = Forge.provider forge in
  let proc = Eio.Stdenv.process_mgr (Context.stdenv cx) in
  Provider.pull_request proc ~dir:(Git.root (Context.repo cx)) n |> check_out cx
