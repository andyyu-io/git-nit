(** The database: schema and queries, one submodule per table. No rules live
    here; see [Rules] and the operations in [Review].

    Every query runs inside {!read} or {!write}, which hold the connection's
    lock for the whole transaction. Caqti runs each statement in a system
    thread, so a query or a wait for SQLite's write lock never blocks other
    fibers. A callback should only make store calls, no git, since it holds the
    lock until it returns. *)

open Database
open Model
open Types

type t
(** A connection. *)

type tx
(** A transaction in progress. *)

val path : common_dir:Path.t -> Path.t
(** Where a repository's database lives. *)

val open_ :
  sw:Eio.Switch.t -> stdenv:Caqti_eio.stdenv -> Path.t -> Migrator.last -> t
(** Open a database, bringing its schema to the code's latest version. *)

val close : t -> unit

val read : t -> (tx -> 'a) -> 'a
(** Run queries that see one snapshot of the database. *)

val write : t -> (tx -> 'a) -> 'a
(** Run queries in a transaction that takes the write lock at once; roll back if
    the callback raises. *)

val data_version : tx -> int
(** Changes whenever another connection commits a write. *)

module Authors : sig
  val kind : tx -> Author.t -> Author_kind.t option
  (** The kind a name acts as, if it has acted. *)

  val insert : tx -> author -> unit

  val all : tx -> author list
  (** Every name that has acted, with its kind, by name. *)
end

module Reviews : sig
  type row = {
    id : Review_id.t;
    title : string;
    body : string;
    author : author;
    branch : string;
    base : string;
    state : Review_state.t;
    latest_verdict : Verdict.t option;
        (** Of the last batch that had one. Read from the batches. *)
    created_at : Time.t;
    updated_at : Time.t;
        (** When its last event was: a snapshot, a batch, a review comment or
            its closing. *)
  }

  val insert :
    tx ->
    title:string ->
    body:string ->
    author:Author.t ->
    branch:string ->
    base:string ->
    created_at:Time.t ->
    Review_id.t
  (** It can't be read until it has an event, which updates it. *)

  val find : tx -> Review_id.t -> row option

  val list :
    tx ->
    ?state:Review_state_kind.t ->
    ?latest_verdict:Latest_verdict.t ->
    Review_order.t ->
    after:Review_cursor.t option ->
    limit:int option ->
    row list
  (** The reviews after a cursor, which must be of the order's sort. *)

  val counts : tx -> review_counts
  (** Kept as reviews change, so reading them doesn't read the reviews. *)

  val open_on_branch : tx -> string -> Review_id.t option
  (** The branch's open review, if any. *)

  val update :
    tx -> ?title:string -> ?body:string -> ?base:string -> Review_id.t -> unit
  (** Set the fields given, and leave the others as they are. *)

  val close : tx -> Review_id.t -> closure -> unit
  (** Set how the review ended, by whom and when. *)
end

module Snapshots : sig
  val all : tx -> Review_id.t -> snapshot list
  (** Oldest first. *)

  val insert : tx -> Review_id.t -> snapshot -> unit
end

module Threads : sig
  type row = {
    n : Thread_no.t;
    snapshot : Snapshot_no.t;
    path : Path.t;
    side : Side.t;
    first : Line.t;
    last : Line.t;
    quoted : string;
    created_by : author;
    created_at : Time.t;  (** When it was published. *)
  }

  val next_no : tx -> Review_id.t -> Thread_no.t
  val insert : tx -> Review_id.t -> row -> unit

  val all : tx -> Review_id.t -> row list
  (** Oldest first. *)

  val exists : tx -> Review_id.t -> Thread_no.t -> bool
end

module Comments : sig
  type row = {
    id : Comment_id.t;
    thread : Thread_no.t;
    author : author;
    body : string;
    suggestion : string option;
    batch : Batch_no.t;
    created_at : Time.t;  (** When it was published. *)
  }

  val insert :
    tx ->
    Review_id.t ->
    Thread_no.t ->
    author:Author.t ->
    body:string ->
    suggestion:string option ->
    batch:Batch_no.t ->
    created_at:Time.t ->
    unit

  val all : tx -> Review_id.t -> row list
  (** Oldest first. *)

  val in_thread : Thread_no.t -> row list -> row list
  (** Of rows already read, one thread's, in the same order. Runs no query. *)

  val in_batch : Batch_no.t -> row list -> row list
  (** Of rows already read, one batch's, in the same order. Runs no query. *)
end

module State_changes : sig
  type row = {
    thread : Thread_no.t;
    author : author;
    state : Thread_state.t;
    snapshot : Snapshot_no.t;
    batch : Batch_no.t;
  }

  val insert :
    tx ->
    Review_id.t ->
    Thread_no.t ->
    author:Author.t ->
    state:Thread_state.t ->
    snapshot:Snapshot_no.t ->
    batch:Batch_no.t ->
    changed_at:Time.t ->
    unit

  val all : tx -> Review_id.t -> row list
  (** Oldest first. *)

  val in_thread : Thread_no.t -> row list -> row list
  (** Of rows already read, one thread's, in the same order. Runs no query. *)

  val in_batch : Batch_no.t -> row list -> row list
  (** Of rows already read, one batch's, in the same order. Runs no query. *)

  val latest : tx -> Review_id.t -> Thread_no.t -> row option
  (** The thread's latest change, if it has one. *)

  val current : tx -> Review_id.t -> Thread_no.t -> Thread_state.t
  (** The thread's state: its latest change, or open. *)
end

module Batches : sig
  type row = {
    n : Batch_no.t;
    author : author;
    verdict : Verdict.t option;
    snapshot : Snapshot_no.t;
    submitted_at : Time.t;
  }

  val next_no : tx -> Review_id.t -> Batch_no.t
  val insert : tx -> Review_id.t -> row -> unit
  val all : tx -> Review_id.t -> row list
end

(** Comments on the review as a whole, in a batch or published by themselves. *)
module Review_comments : sig
  val next_no : tx -> Review_id.t -> Review_comment_no.t
  val insert : tx -> Review_id.t -> review_comment -> unit

  val all : tx -> Review_id.t -> review_comment list
  (** Oldest first. *)

  val in_batch : Batch_no.t -> review_comment list -> review_comment option
  (** Of comments already read, the one submitted in a batch. Runs no query. *)
end

module Drafts : sig
  type start = {
    thread : New_thread.t;
    quoted : string;  (** The lines as they were when it was drafted. *)
  }

  type action =
    [ `Start_thread of start | `Reply of reply | `Set_state of state_change ]

  type row = {
    id : Draft_entry_id.t;
    snapshot : Snapshot_no.t;  (** The latest when it was drafted. *)
    drafted_at : Time.t;
    action : action;
  }

  val insert :
    tx ->
    Review_id.t ->
    author:Author.t ->
    snapshot:Snapshot_no.t ->
    drafted_at:Time.t ->
    action ->
    Draft_entry_id.t

  val find :
    tx -> Review_id.t -> author:Author.t -> Draft_entry_id.t -> row option
  (** Only if the author has that entry. *)

  val list : tx -> Review_id.t -> author:Author.t -> row list
  (** In the order they were drafted. *)

  val set_body :
    tx -> Review_id.t -> author:Author.t -> Draft_entry_id.t -> string -> bool
  (** Replace an entry's text; whether the author had that entry. *)

  val delete : tx -> Review_id.t -> author:Author.t -> Draft_entry_id.t -> bool
  (** Whether the author had that entry. *)

  val clear : tx -> Review_id.t -> author:Author.t -> unit
end

module Events : sig
  type kind =
    | Snapshot_published of Snapshot_no.t
    | Batch_published of Batch_no.t
    | Review_comment_published of Review_comment_no.t
    | Review_closed

  type row = { seq : Event_seq.t; review : Review_id.t; kind : kind }

  val insert :
    tx -> Review_id.t -> kind -> author:Author.t -> occurred_at:Time.t -> unit

  val after : tx -> Review_id.t -> viewer:Author.t -> Event_seq.t -> row list
  (** Events after a point that someone other than the viewer caused. *)

  val since : tx -> Event_seq.t -> limit:int -> row list
  (** Up to [limit] events on any review after a point, whoever caused them. *)

  val latest : tx -> Event_seq.t
  (** The last event's position, or 0 if there are none. *)
end

module Cursors : sig
  val get : tx -> Review_id.t -> Author.t -> Event_seq.t

  val advance : tx -> Review_id.t -> Author.t -> Event_seq.t -> unit
  (** Moves the cursor forward to a position; one already past it stays. *)
end

module Viewed_files : sig
  type row = {
    path : Path.t;
        (** The file's path in the diff: the new one, or the old one if it was
            deleted. *)
    blobs : file_blobs;
        (** Stored as the nullable columns [old_blob] and [new_blob]; a row with
            neither fails to read. *)
    viewed_at : Time.t;
  }
  (** A file someone marked viewed, with its blobs as the review's diff had them
      then. *)

  val set : tx -> Review_id.t -> viewer:Author.t -> row -> unit
  (** Mark a file viewed, replacing any earlier mark of the same path. *)

  val delete : tx -> Review_id.t -> viewer:Author.t -> Path.t -> unit

  val all : tx -> Review_id.t -> viewer:Author.t -> row list
  (** Oldest first. *)
end
