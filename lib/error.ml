(* Every way a request can break a rule. Operations raise [Error]. *)

open Types

(* Actions limited to one role. *)
type action =
  | Address_thread
  | Resolve_thread
  | Reopen_thread
  | Approve
  | Request_changes
  | Close_review

type t =
  | Review_not_found of Review_id.t
  | Thread_not_found of Review_id.t * Thread_no.t
  | Review_closed of Review_id.t
  | Open_review_exists of string * Review_id.t
  | Author_only of action
  | Reviewer_only of action
  | Invalid_thread_transition of Thread_no.t * Thread_state.t * Thread_state.t
  | Nothing_to_submit of Review_id.t
  | Invalid_line_range of Line_range.t
  | Lines_out_of_range of string * Line_range.t * int
  | Path_not_in_revision of string * Oid.t
  | Detached_head
  | Branch_not_found of string
  | No_merge_base of string * Oid.t
  | Git_failed of string list * string

exception Error of t

let fail e = raise (Error e)

(* The [error] field of a failure, for callers to branch on. *)
let kind = function
  | Review_not_found _ -> "review_not_found"
  | Thread_not_found _ -> "thread_not_found"
  | Review_closed _ -> "review_closed"
  | Open_review_exists _ -> "open_review_exists"
  | Author_only _ -> "author_only"
  | Reviewer_only _ -> "reviewer_only"
  | Invalid_thread_transition _ -> "invalid_thread_transition"
  | Nothing_to_submit _ -> "nothing_to_submit"
  | Invalid_line_range _ -> "invalid_line_range"
  | Lines_out_of_range _ -> "lines_out_of_range"
  | Path_not_in_revision _ -> "path_not_in_revision"
  | Detached_head -> "detached_head"
  | Branch_not_found _ -> "branch_not_found"
  | No_merge_base _ -> "no_merge_base"
  | Git_failed _ -> "git_failed"

let action_text = function
  | Address_thread -> "mark a thread addressed"
  | Resolve_thread -> "resolve a thread"
  | Reopen_thread -> "reopen a thread"
  | Approve -> "approve"
  | Request_changes -> "request changes"
  | Close_review -> "close the review"

(* The [message] field of a failure, for people. *)
let message = function
  | Review_not_found r -> Printf.sprintf "no review %s" (Review_id.to_string r)
  | Thread_not_found (r, t) ->
      Printf.sprintf "review %s has no thread %s" (Review_id.to_string r)
        (Thread_no.to_string t)
  | Review_closed r ->
      Printf.sprintf "review %s is closed" (Review_id.to_string r)
  | Open_review_exists (b, r) ->
      Printf.sprintf "branch %s already has open review %s" b
        (Review_id.to_string r)
  | Author_only a ->
      Printf.sprintf "only the review's author may %s" (action_text a)
  | Reviewer_only a -> Printf.sprintf "only a reviewer may %s" (action_text a)
  | Invalid_thread_transition (t, from, to_) ->
      Printf.sprintf "thread %s is %s and can't become %s"
        (Thread_no.to_string t)
        (Thread_state.to_string from)
        (Thread_state.to_string to_)
  | Nothing_to_submit r ->
      Printf.sprintf
        "nothing to submit on review %s: no drafts, no body and no verdict"
        (Review_id.to_string r)
  | Invalid_line_range l ->
      Printf.sprintf
        "invalid line range %s: lines start at 1 and the range must not be \
         backwards"
        (Line_range.to_string l)
  | Lines_out_of_range (p, l, len) ->
      Printf.sprintf "lines %s are outside %s, which has %d lines"
        (Line_range.to_string l) p len
  | Path_not_in_revision (p, oid) ->
      Printf.sprintf "%s doesn't exist in %s" p (Oid.short oid)
  | Detached_head -> "HEAD is detached; check out the branch to review"
  | Branch_not_found b -> Printf.sprintf "no branch %s" b
  | No_merge_base (base, head) ->
      Printf.sprintf "%s and %s have no common ancestor" base (Oid.short head)
  | Git_failed (args, err) ->
      Printf.sprintf "git %s failed: %s" (String.concat " " args)
        (String.trim err)
