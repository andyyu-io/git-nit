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
val store : t -> Store.t
val actor : t -> author
val clock : t -> float Eio.Time.clock_ty Eio.Resource.t
val stdenv : t -> Eio_unix.Stdenv.base

val with_repo : t -> Git.repo -> t
(** The same, in another worktree. *)

val with_actor : t -> author -> t

val act : t -> (Store.tx -> 'a) -> 'a
(** A write that records something the actor did. Records the kind they act as
    the first time their name acts, and fails with {!Error.Author_kind_mismatch}
    if it acted as the other kind before. *)

val done_to : Review_id.t -> t -> Logs.Tag.set
(** The fields of something the actor did to a review. *)
