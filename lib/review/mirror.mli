open Model
open Storage
open Types

(** What is published on a review of a pull request: a copy of what its forge
    has, as {!Pull_requests} last read it. Threads and batches are numbered by
    time. Publishing fails with {!Error.Pull_request_read_only} for now. *)

include Published.S

val last_read :
  Store.tx -> Review_id.t -> forge_kind -> Forge.Provider.contents option
(** What the forge said the last time it was asked; [None] if it hasn't been, or
    not since git-nit changed what it asks. *)
