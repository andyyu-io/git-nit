open Model
open Storage
open Types

(** What is published on a review of a pull request: a copy of what its forge
    has, as {!Pull_requests} last read it. A thread keeps the number it had when
    first read; batches are numbered by time. *)

include Published.S

val last_read :
  Store.tx -> Review_id.t -> forge_kind -> Forge.Provider.contents option
(** What the forge said the last time it was asked; [None] if it hasn't been, or
    not since git-nit changed what it asks. *)

val batch_no :
  Store.tx -> Store.Reviews.row -> Forge_review_id.t -> Batch_no.t option
(** The batch that a forge's review of this id is, if it's been read. *)

val review_comment :
  Store.tx -> Store.Reviews.row -> Comment_id.t -> review_comment option
(** The comment on the pull request as a whole that has this id on the forge, if
    it's been read. *)

val forge_threads :
  Store.tx -> Review_id.t -> (Thread_no.t * Forge_thread_id.t) list
(** The forge's id of each thread that {!read} gives. *)
