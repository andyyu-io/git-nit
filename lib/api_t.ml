(* Auto-generated from "api.atd" *)
[@@@ocaml.warning "-27-32-33-35-39"]

type verdict = [
    `Comment (** Nothing; the batch only publishes drafts or a note. *)
  | `Approve (** Reviewer only; marks the review approved. *)
  | `Request_changes
      (** Reviewer only; takes an approved review back to open. *)
]

type time = Ids.Time.t

type thread_state = [
    `Open (** Waiting for the author to deal with it. *)
  | `Addressed
      (**
        The author says it is dealt with as of a revision, and waits for a
        reviewer to resolve or reopen it.
      *)
  | `Resolved (** A reviewer agreed it is done. *)
]

type thread_no = Ids.Thread_no.t

type side = [
    `Old (** The merge base: the code as it was before the branch. *)
  | `New (** The branch head: the code as the branch makes it. *)
]

type revision_no = Ids.Revision_no.t

type review_id = Ids.Review_id.t

type comment_id = Ids.Comment_id.t

type author = Ids.Author.t

type comment = {
  id: comment_id;
  author: author;
  body: string;
  suggestion: string option;
  at: time;
  draft: bool
}

type thread = {
  review: review_id;
  n: thread_no;
  revision: revision_no;
  path: string;
  side: side;
  start: int;
  end_: int;
  quoted: string;
  outdated: bool;
  state: thread_state;
  pending_state: thread_state option;
  addressed_in: revision_no option;
  comments: comment list
}

type oid = Ids.Oid.t

type revision = { n: revision_no; base: oid; head: oid; at: time }

type revision_event = { review: review_id; revision: revision }

type review_state = [
    `Open (** Under review. *)
  | `Approved
      (**
        A reviewer approved it. Nothing else happens; the author decides what
        to do next, e.g. open the PR. Still accepts comments.
      *)
  | `Closed (** The author ended it. Accepts nothing more. *)
]

type review_summary = {
  id: review_id;
  title: string;
  author: author;
  branch: string;
  base: string;
  state: review_state;
  latest_revision: revision_no;
  open_threads: int;
  addressed_threads: int
}

type batch_no = Ids.Batch_no.t

type batch = {
  n: batch_no;
  author: author;
  verdict: verdict;
  body: string option;
  revision: revision_no;
  threads: thread_no list;
  at: time
}

type review_detail = {
  id: review_id;
  title: string;
  author: author;
  branch: string;
  base: string;
  state: review_state;
  latest_revision: revision_no;
  open_threads: int;
  addressed_threads: int;
  body: string;
  revisions: revision list;
  batches: batch list;
  threads: thread list
}

type review = {
  id: review_id;
  title: string;
  author: author;
  branch: string;
  base: string;
  state: review_state;
  latest_revision: revision_no;
  open_threads: int;
  addressed_threads: int;
  body: string;
  revisions: revision list
}

type closed_event = { review: review_id }

type batch_event = { review: review_id; batch: batch; threads: thread list }

type event = [
    `Revision of revision_event (** The branch moved. *)
  | `Batch of batch_event (** A batch was submitted. *)
  | `Closed of closed_event (** The author closed the review. *)
]
