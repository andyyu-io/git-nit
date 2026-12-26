(* What has been published on a review, and where it is kept. *)

open Model
open Storage
open Types

(* The version of the code that something was published on. *)
type made_on =
  | Patchset of Patchset_no.t
  | Commit of Oid.t  (** The head on the forge then. *)

type thread = {
  n : Thread_no.t;
  made_on : made_on;
  path : Path.t;
  side : Side.t;
  lines : Line_range.t;
  quoted : string;
  created_by : author;
  created_at : Time.t;
  state : Thread_state.t;
  addressed_in : Patchset_no.t option;
}

type batch = {
  n : Batch_no.t;
  author : author;
  verdict : Verdict.t;
  dismissed : bool;
  body : string option;
  made_on : made_on option;
  submitted_at : Time.t;
}

type contents = {
  threads : thread list;
  comments : Store.Comments.row list;
  states : Store.State_changes.row list;
      (** Those made in a batch, where that is known. *)
  batches : batch list;
}
(** Each oldest first. *)

let find_thread contents tn =
  contents.threads
  |> List.find_opt @@ fun (t : thread) -> Thread_no.equal t.n tn

type outcome = {
  batch : Batch_no.t;
  entries : int;  (** How many the draft had. *)
  conflicts : conflicting_change list;
}

module type S = sig
  val read : Store.tx -> Store.Reviews.row -> contents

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
