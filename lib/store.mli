(** The database: schema and queries, one submodule per table. No rules live
    here; see {!Rules} and {!Core}. Nothing here starts a transaction; callers
    group writes with {!transaction}. *)

open Types

type t

val path : common_dir:string -> string
(** Where a repository's database lives. *)

val open_ : string -> t
(** Open a database, creating or upgrading its schema. *)

val close : t -> unit
val transaction : t -> (unit -> 'a) -> 'a

val data_version : t -> int
(** Changes whenever another connection commits a write. *)

module Reviews : sig
  type row = {
    id : Review_id.t;
    title : string;
    body : string;
    author : Author.t;
    branch : string;
    base : string;
    state : Review_state.t;
    created_at : Time.t;
  }

  val insert :
    t ->
    title:string ->
    body:string ->
    author:Author.t ->
    branch:string ->
    base:string ->
    at:Time.t ->
    Review_id.t

  val find : t -> Review_id.t -> row option
  val list : t -> Review_state.t option -> row list

  val live_on_branch : t -> string -> Review_id.t option
  (** The branch's review that isn't closed, if any. *)

  val set_state : t -> Review_id.t -> Review_state.t -> unit
end

module Revisions : sig
  val all : t -> Review_id.t -> revision list
  (** Oldest first. *)

  val insert : t -> Review_id.t -> revision -> unit
end

module Threads : sig
  type row = {
    n : Thread_no.t;
    revision : Revision_no.t;
    path : string;
    side : Side.t;
    first : int;
    last : int;
    quoted : string;
    created_by : Author.t;
  }

  val next_no : t -> Review_id.t -> Thread_no.t
  val insert : t -> Review_id.t -> row -> unit

  val visible : t -> Review_id.t -> viewer:Author.t -> row list
  (** Published threads, and the viewer's drafts. *)
end

module Comments : sig
  type row = {
    id : Comment_id.t;
    thread : Thread_no.t;
    author : Author.t;
    body : string;
    suggestion : string option;
    batch : Batch_no.t option;
    at : Time.t;
  }

  val insert :
    t ->
    Review_id.t ->
    Thread_no.t ->
    author:Author.t ->
    body:string ->
    suggestion:string option ->
    at:Time.t ->
    Comment_id.t

  val visible : t -> Review_id.t -> viewer:Author.t -> row list
  (** Published comments, and the viewer's drafts, oldest first. *)
end

module State_changes : sig
  type row = {
    thread : Thread_no.t;
    author : Author.t;
    state : Thread_state.t;
    revision : Revision_no.t;
    batch : Batch_no.t option;
  }

  val insert :
    t ->
    Review_id.t ->
    Thread_no.t ->
    author:Author.t ->
    state:Thread_state.t ->
    revision:Revision_no.t ->
    at:Time.t ->
    unit

  val visible : t -> Review_id.t -> viewer:Author.t -> row list
  (** Published state changes, and the viewer's drafts, oldest first. *)
end

module Batches : sig
  type row = {
    n : Batch_no.t;
    author : Author.t;
    verdict : Verdict.t;
    body : string option;
    revision : Revision_no.t;
    at : Time.t;
  }

  val next_no : t -> Review_id.t -> Batch_no.t
  val insert : t -> Review_id.t -> row -> unit
  val all : t -> Review_id.t -> row list

  val publish_drafts : t -> Review_id.t -> author:Author.t -> Batch_no.t -> int
  (** Put the author's draft comments and state changes into a batch; how many
      there were. *)
end

module Events : sig
  type kind =
    | Revision_published of Revision_no.t
    | Batch_published of Batch_no.t
    | Review_closed

  type row = { seq : Event_seq.t; kind : kind }

  val insert : t -> Review_id.t -> kind -> author:Author.t -> at:Time.t -> unit

  val after : t -> Review_id.t -> viewer:Author.t -> Event_seq.t -> row list
  (** Events after a point that someone other than the viewer caused. *)

  val last_seq : t -> Review_id.t -> Event_seq.t
end

module Cursors : sig
  val get : t -> Review_id.t -> Author.t -> Event_seq.t
  val set : t -> Review_id.t -> Author.t -> Event_seq.t -> unit
end
