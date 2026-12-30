open Model
open Types

let describe cx : repository = { common_dir = Git.common_dir (Context.repo cx) }

let require_commit cx oid =
  if not (Git.commit_exists (Context.repo cx) oid) then
    Error.fail (Commit_not_found oid)

let head cx = Git.head (Context.repo cx)

let commits cx ~from ~to_ =
  require_commit cx from;
  require_commit cx to_;
  Git.commits (Context.repo cx) ~from ~to_

let diff cx ~from ~to_ =
  require_commit cx from;
  require_commit cx to_;
  Git.diff (Context.repo cx) ~from ~to_

let blob cx id =
  Git.blob (Context.repo cx) id |> Error.or_fail (Blob_not_found id)

let commit cx oid =
  Git.commit (Context.repo cx) oid |> Error.or_fail (Commit_not_found oid)

let file cx oid path =
  require_commit cx oid;
  Git.file (Context.repo cx) oid path
  |> Error.or_fail (File_not_found (path, oid))

(* Branches *)

let default_base cx =
  Git.default_branch (Context.repo cx) |> Option.value ~default:"main"

let branch_at cx commit =
  Git.branches (Context.repo cx)
  |> List.find_map @@ fun ({ name; head } : Git.branch_head) ->
     if Oid.equal head commit then Some name else None
