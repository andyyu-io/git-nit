(* What has been published on a review, and where it is kept. *)

open Model
open Storage
open Types

(* The version of the code that something was published on. *)
type made_on =
  | Patchset of Patchset_no.t
  | Commit of Oid.t  (** The head on the forge then. *)

(* What the viewer may do. *)
type 'a allowed =
  | By_role  (** What {!Rules} gives their role. *)
  | Only of 'a list  (** What the forge said. *)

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
  moves : Thread_state.t allowed;  (** The states it may be moved to. *)
}

(* Whether the viewer submitted a batch. *)
type writer =
  | By_name  (** If their name is its author's. *)
  | Viewer
  | Someone_else

type batch = {
  n : Batch_no.t;
  author : author;
  verdict : Verdict.t;
  dismissed : bool;
  made_on : made_on option;
  writer : writer;
  submitted_at : Time.t;
}

type contents = {
  threads : thread list;
  comments : Store.Comments.row list;
  states : Store.State_changes.row list;
      (** Those made in a batch, where that is known. *)
  batches : batch list;
  review_comments : review_comment list;
  verdicts : Verdict.t allowed;
}
(** Each oldest first. *)

let find_thread contents tn =
  contents.threads
  |> List.find_opt @@ fun (t : thread) -> Thread_no.equal t.n tn

let require_thread rid contents tn =
  find_thread contents tn |> Error.or_fail (Thread_not_found (rid, tn))

type outcome = {
  batch : Batch_no.t option;  (** If it became one that we have. *)
  entries : int;  (** How many the draft had. *)
  conflicts : conflicting_change list;
  failures : failed_change list;
}

module type S = sig
  val read : Store.tx -> Store.Reviews.row -> contents
end
