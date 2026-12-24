(** Someone acting on a repository: its working tree, its database and who acts.
    Every operation of git-nit takes one, whether for the CLI or the web server.

    An operation raises {!Error.Error} when the request breaks a rule. Its
    writes happen in one immediate transaction, so concurrent callers see each
    operation whole or not at all. Any operation on a review first records a new
    patchset if the review's branch has moved. *)

open Model
open Types

type t = Context.t

val with_open :
  Eio_unix.Stdenv.base -> dir:Path.t -> actor:Identity.t -> (t -> 'a) -> 'a
(** Run as [actor] with the repository containing [dir] and its database. *)

val actor : t -> author
(** Who the operations act as. Each operation that changes something the actor
    asked to (requesting, editing the description, drafting, editing or
    discarding a draft entry, submitting, closing, marking a file viewed or not)
    records the kind they act as the first time their name acts, and fails with
    {!Error.Author_kind_mismatch} if the name acted as the other kind before. *)

val acting_as : t -> author -> t
(** The same repository and database, acting as another author: the web UI
    requests a review on an agent's behalf this way. *)

val authors : t -> author list
(** Every name that has acted, with the kind it acts as, by name. *)
