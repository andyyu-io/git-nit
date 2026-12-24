open Model
open Types

let describe session : repository =
  { common_dir = Git.common_dir (Context.repo session) }

let require_commit session oid =
  if not (Git.commit_exists (Context.repo session) oid) then
    Error.fail (Commit_not_found oid)

let head session = Git.head (Context.repo session)

let commits session ~from ~to_ =
  require_commit session from;
  require_commit session to_;
  Git.commits (Context.repo session) ~from ~to_

let diff session ~from ~to_ =
  require_commit session from;
  require_commit session to_;
  Git.diff (Context.repo session) ~from ~to_

let blob session id =
  match Git.blob (Context.repo session) id with
  | Some contents -> contents
  | None -> Error.fail (Blob_not_found id)

let commit session oid =
  match Git.commit (Context.repo session) oid with
  | Some c -> c
  | None -> Error.fail (Commit_not_found oid)

let file session oid path =
  require_commit session oid;
  match Git.file (Context.repo session) oid path with
  | Some file -> file
  | None -> Error.fail (File_not_found (path, oid))

(* Branches *)

let default_base = "main"

let branch_at session commit =
  List.find_map
    (fun ({ name; head } : Git.branch_head) ->
      if Oid.equal head commit then Some name else None)
    (Git.branches (Context.repo session))
