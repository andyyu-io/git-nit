(* What the operations log: a line at info for each change to a review, once it's
   committed. *)

open Model
open Types
include (val Logging.source "git-nit.review" ~doc:"Changes to reviews")

let review =
  Logging.field "review" ~doc:"The review." @@ fun id ->
  `Int (Review_id.to_int id)

let actor =
  Logging.field "actor" ~doc:"Who did it." @@ fun name ->
  `String (Author.to_string name)

let branch = Logging.string "branch" ~doc:"The branch under review."
let base = Logging.string "base" ~doc:"The branch it would merge into."

let head =
  Logging.field "head" ~doc:"The branch's commit." @@ fun oid ->
  `String (Oid.to_string oid)

let snapshot =
  Logging.field "snapshot" ~doc:"A snapshot of the review." @@ fun n ->
  `Int (Snapshot_no.to_int n)

let batch =
  Logging.field "batch" ~doc:"A batch of the review." @@ fun n ->
  `Int (Batch_no.to_int n)

let review_comment =
  Logging.field "comment" ~doc:"A comment on the review as a whole." @@ fun n ->
  `Int (Review_comment_no.to_int n)

let verdict =
  Logging.field "verdict" ~doc:"What the batch says of the review." @@ fun v ->
  `String (Verdict.to_string v)

let outcome =
  Logging.field "outcome" ~doc:"How the review ended." @@ fun o ->
  `String (Review_outcome.to_string o)

let entry =
  Logging.field "entry" ~doc:"An entry in the actor's draft." @@ fun id ->
  `Int (Draft_entry_id.to_int id)

let entries = Logging.int "entries" ~doc:"How many entries the draft had."

let conflicts =
  Logging.int "conflicts" ~doc:"How many state changes no longer applied."

let path = Logging.path "path" ~doc:"A file in the repository."
let root = Logging.path "root" ~doc:"The worktree."
let database = Logging.path "database" ~doc:"The file reviews are kept in."
let command = Logging.string "command" ~doc:"The project's index command."

let commit =
  Logging.field "commit" ~doc:"The commit indexed." @@ fun oid ->
  `String (Oid.to_string oid)

let files = Logging.int "files" ~doc:"How many files the index covers."

let occurrences =
  Logging.int "occurrences" ~doc:"How many places the index knows names at."

let events = Logging.int "events" ~doc:"How many events."
let port = Logging.field "port" ~doc:"A port." (fun (p : Port.t) -> `Int p)
