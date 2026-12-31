open Database
open Model

type t = Db.t
type tx = Db.tx

let path ~common_dir = Path.(common_dir / "git-nit.db")

let open_ ~sw ~stdenv path last =
  let db = Db.open_ ~sw ~stdenv path in
  let target = List.length Migrations.all in
  match Migrator.run db last ~target Migrations.all with
  | Ok () -> db
  | Error problems ->
      Db.close db;
      Error.fail (Schema_mismatch problems)

let close = Db.close
let read = Db.read
let write = Db.write
let data_version = Db.data_version

module Authors = Authors
module Reviews = Reviews
module Patchsets = Patchsets
module Threads = Threads
module Comments = Comments
module State_changes = State_changes
module Batches = Batches
module Review_comments = Review_comments
module Drafts = Drafts
module Events = Events
module Cursors = Cursors
module Viewed_files = Viewed_files
module Mirrors = Mirrors
module Mirrored_threads = Mirrored_threads
module Forge_drafts = Forge_drafts
