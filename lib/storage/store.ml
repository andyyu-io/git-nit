open Database
open Model

type t = Db.t
type tx = Db.tx

let path ~common_dir = Path.(common_dir / "git-nit.db")

(* Version numbers, compared part by part. *)
let version_parts version =
  version |> String.split_on_char '.' |> List.map int_of_string

let require_sqlite db =
  let found = Db.read db Db.sqlite_version in
  let needed = Migrations.sqlite_needed in
  if compare (version_parts found) (version_parts needed) < 0 then begin
    Db.close db;
    Error.fail (Sqlite_too_old { found; needed })
  end

let open_ ~sw ~stdenv path last =
  let db = Db.open_ ~sw ~stdenv path in
  require_sqlite db;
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
