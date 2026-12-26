(* What has been published on a review, and where it is kept. *)

open Model
open Storage
open Types

type contents = {
  threads : Store.Threads.row list;
  comments : Store.Comments.row list;
  states : Store.State_changes.row list;
  batches : Store.Batches.row list;
}
(** Each oldest first. *)

let has_thread contents tn =
  contents.threads
  |> List.exists @@ fun (t : Store.Threads.row) -> Thread_no.equal t.n tn

let thread_state contents tn =
  contents.states |> Store.State_changes.in_thread tn |> Views.thread_state

type outcome = {
  batch : Batch_no.t;
  entries : int;  (** How many the draft had. *)
  conflicts : conflicting_change list;
}

module type S = sig
  val read : Store.tx -> Review_id.t -> contents

  val publish :
    Context.t ->
    Store.Reviews.row ->
    Verdict.t ->
    body:string option ->
    patchset:Patchset_no.t ->
    outcome
  (** Publish the actor's draft as one batch on the patchset, and empty it. The
      caller has checked that the actor may give the verdict. *)
end
