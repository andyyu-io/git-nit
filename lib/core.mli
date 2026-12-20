(** The operations of git-nit, shared by the CLI and the web server.

    Every operation acts as one person, the environment's actor, and raises
    {!Error.Error} when the request breaks a rule. Writes happen in one
    immediate transaction, so concurrent callers see each operation whole or not
    at all. Any operation on a review first records a new revision if the
    review's branch has moved. *)

open Types

type env

val with_env : dir:string -> actor:Author.t -> (env -> 'a) -> 'a
(** Run with the repository containing [dir] and its database. *)

(** {1 Reviews} *)

val request : env -> title:string -> body:string -> base:string -> review
(** Open a review of the branch checked out in the repository's working tree. *)

val list : env -> Review_state.t option -> review_summary list
val show : env -> Review_id.t -> review_detail
val threads : env -> Review_id.t -> Thread_state.t option -> thread list

val close : env -> Review_id.t -> review
(** Author only. *)

(** {1 Drafts}

    Nothing here is seen by others until {!submit}. *)

val comment : env -> Review_id.t -> New_thread.t -> thread
(** Start a thread on lines of the latest revision. *)

val reply : env -> Review_id.t -> Thread_no.t -> string -> comment

val addressed :
  env -> Review_id.t -> Thread_no.t -> body:string option -> thread
(** Author only. *)

val resolve : env -> Review_id.t -> Thread_no.t -> thread
(** Reviewer only. *)

val reopen : env -> Review_id.t -> Thread_no.t -> body:string option -> thread
(** Reviewer only. *)

val submit : env -> Review_id.t -> Verdict.t -> body:string option -> batch
(** Publish the actor's drafts as one batch. Approving or requesting changes is
    for reviewers only. *)

(** {1 Events} *)

val pending_events : env -> Review_id.t -> event list
(** What others published on the review since the actor last looked; moves the
    actor's cursor past it. *)

type watch_mode =
  | Follow  (** Until the review is closed. *)
  | Once  (** Until the first non-empty set of events. *)

val watch :
  ?sleep:(float -> unit) ->
  env ->
  Review_id.t ->
  watch_mode ->
  (event -> unit) ->
  unit
(** Hand each event to the callback as others publish it. [sleep] defaults to
    [Unix.sleepf]; the server passes Eio's. *)
