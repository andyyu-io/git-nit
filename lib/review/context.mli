(** What a {!Session.t} holds, for the operations. {!Review} leaves this module
    out, so that no caller reaches the store but through an operation. *)

open Model
open Storage
open Types

type t

val make :
  repo:Git.repo ->
  store:Store.t ->
  actor:author ->
  clock:float Eio.Time.clock_ty Eio.Resource.t ->
  stdenv:Eio_unix.Stdenv.base ->
  t

val repo : t -> Git.repo
val actor : t -> author
val actor_name : t -> Author.t
val clock : t -> float Eio.Time.clock_ty Eio.Resource.t
val stdenv : t -> Eio_unix.Stdenv.base

val with_repo : t -> Git.repo -> t
(** The same, in another worktree. *)

val with_actor : t -> author -> t

val read : t -> (Store.tx -> 'a) -> 'a
(** Read the store in one transaction. *)

val act : t -> (Store.tx -> 'a) -> 'a
(** Write anything the actor asked for, in one transaction. Records the kind
    they act as the first time their name acts, and fails with
    {!Error.Author_kind_mismatch} if it acted as the other kind before. *)

val write : t -> (Store.tx -> 'a) -> 'a
(** Write only what happens as a side effect of reading, where the actor asked
    for no change: recording a snapshot when the branch is found to have moved,
    and moving the event cursor. Use {!act} for the rest.

    It doesn't check the actor's kind. If it did, reading could fail with
    {!Error.Author_kind_mismatch} depending on whether the branch had moved, and
    could fix a new name's kind just because it looked at a review. *)

val done_to : Review_id.t -> t -> Logging.field list -> Logging.field list
(** The fields of something the actor did to a review. *)
