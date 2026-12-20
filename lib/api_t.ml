(* Auto-generated from "api.atd" *)
[@@@ocaml.warning "-27-32-33-35-39"]

type verdict = [
    `Comment (** Nothing; the batch only publishes drafts or a note. *)
  | `Approve (** Reviewer only; marks the review approved. *)
  | `Request_changes
      (** Reviewer only; takes an approved review back to open. *)
]

(** A moment, as RFC 3339 in UTC. *)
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

type side = [
    `Old (** The merge base: the code as it was before the branch. *)
  | `New (** The branch head: the code as the branch makes it. *)
]

type thread_start = {
  path: string (** The file, relative to the repository root. *);
  side: side (** Which side of the diff the lines are on. *);
  start: int (** The first line, 1-based. *);
  end_: int (** The last line, inclusive. *);
  quoted: string (** The lines as they were when it was drafted. *);
  body: string (** The first comment, as markdown. *);
  suggestion: string option
    (** Replacement text for the lines, if the comment proposes one. *)
}

(** A thread within its review; numbered from 1 in each review. *)
type thread_no = Ids.Thread_no.t

(**
  A revision within its review: 1 is the branch when the review was
  requested, and each later number is a new head of the branch.
*)
type revision_no = Ids.Revision_no.t

(** A review, unique in the repository; numbered from 1. *)
type review_id = Ids.Review_id.t

(** A comment, unique in the repository. *)
type comment_id = Ids.Comment_id.t

(** A person or agent, by the name they act under. *)
type author = Ids.Author.t

type comment = {
  id: comment_id (** The comment's id. *);
  author: author (** Who wrote it. *);
  body: string (** The text, as markdown. *);
  suggestion: string option
    (**
      Replacement text for the thread's lines, if the comment proposes one.
    *);
  created_at: time
    (** When it was published: when the batch it came in was submitted. *)
}

type anchor = [
    `Current
      (** The file is unchanged on this side since the thread's revision. *)
  | `Outdated
      (**
        The file changed on this side since the thread's revision, so the
        quoted lines may have moved or gone.
      *)
]

type thread = {
  review: review_id (** The review it is on. *);
  n: thread_no (** The thread's number in its review. *);
  revision: revision_no
    (** The revision it was started on; its lines refer to that revision. *);
  path: string (** The file, relative to the repository root. *);
  side: side (** Which side of the diff the lines are on. *);
  start: int (** The first line, 1-based. *);
  end_: int (** The last line, inclusive. *);
  quoted: string (** The lines as they were when the thread started. *);
  created_by: author (** Who started it. *);
  created_at: time
    (**
      When it was published: when the batch that started it was submitted.
    *);
  anchor: anchor
    (** Whether the quoted lines still match the latest revision. *);
  state: thread_state (** The state everyone sees, from submitted batches. *);
  addressed_in: revision_no option
    (** When addressed: the revision the author says deals with it. *);
  comments: comment list
    (** The comments the viewer can see, oldest first. *)
}

(** An entry in someone's draft, unique in the repository. *)
type draft_entry_id = Ids.Draft_entry_id.t

type conflicting_change = {
  entry: draft_entry_id (** The draft entry it came from. *);
  thread: thread_no (** The thread. *);
  wanted: thread_state (** The state the entry asked for. *);
  found: thread_state (** The state the thread was in at submit. *);
  conflicted_with: author
    (**
      Who made the latest change to the thread: the one this conflicts with.
    *)
}

(**
  A batch within its review; numbered from 1 in each review, in the order
  they were submitted.
*)
type batch_no = Ids.Batch_no.t

type batch = {
  n: batch_no (** The batch's number in its review. *);
  author: author (** Who submitted it. *);
  verdict: verdict (** What it says about the review as a whole. *);
  body: string option (** A note on the review as a whole. *);
  revision: revision_no (** The latest revision when it was submitted. *);
  threads: thread_no list
    (** The threads it has comments or state changes on. *);
  submitted_at: time (** When it was submitted. *)
}

type submitted = {
  batch: batch (** The batch the draft became. *);
  conflicts: conflicting_change list
    (**
      State changes that could not be applied; empty when everything applied.
    *)
}

type state_change = {
  thread: thread_no (** The thread to change. *);
  state: thread_state (** The state to move it to. *);
  body: string option (** A comment posted with the change, as markdown. *)
}

type serving = { url: string (** Where the web UI is. *) }

(** A git commit id, in full. *)
type oid = Ids.Oid.t

type revision = {
  n: revision_no (** Which revision this is. *);
  base: oid
    (**
      The merge base of the branch and the review's base branch at this
      revision: what the Old side shows.
    *);
  head: oid (** The branch head at this revision: what the New side shows. *);
  seen_at: time (** When git-nit saw the branch move here. *)
}

type revision_event = {
  review: review_id (** The review whose branch moved. *);
  revision: revision (** The new revision. *)
}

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
  id: review_id (** The review's id. *);
  title: string (** One line saying what the change is. *);
  author: author
    (** Who requested the review; everyone else is a reviewer. *);
  branch: string (** The branch under review. *);
  base: string (** The branch it would merge into, e.g. main. *);
  state: review_state (** Where the review is. *);
  latest_revision: revision_no
    (** The newest revision; new threads go on it. *);
  open_threads: int (** Threads waiting for the author. *);
  addressed_threads: int (** Threads waiting for a reviewer. *)
}

type review_patch = {
  state: review_state
    (**
      The state to move it to. Only closed can be set; approved comes from a
      verdict.
    *)
}

type review_detail = {
  id: review_id (** The review's id. *);
  title: string (** One line saying what the change is. *);
  author: author
    (** Who requested the review; everyone else is a reviewer. *);
  branch: string (** The branch under review. *);
  base: string (** The branch it would merge into, e.g. main. *);
  state: review_state (** Where the review is. *);
  latest_revision: revision_no
    (** The newest revision; new threads go on it. *);
  open_threads: int (** Threads waiting for the author. *);
  addressed_threads: int (** Threads waiting for a reviewer. *);
  body: string (** The longer description; may be empty. *);
  revisions: revision list (** Every revision, oldest first. *);
  batches: batch list (** Every submitted batch, oldest first. *);
  threads: thread list (** Every thread the viewer can see, by number. *)
}

type review = {
  id: review_id (** The review's id. *);
  title: string (** One line saying what the change is. *);
  author: author
    (** Who requested the review; everyone else is a reviewer. *);
  branch: string (** The branch under review. *);
  base: string (** The branch it would merge into, e.g. main. *);
  state: review_state (** Where the review is. *);
  latest_revision: revision_no
    (** The newest revision; new threads go on it. *);
  open_threads: int (** Threads waiting for the author. *);
  addressed_threads: int (** Threads waiting for a reviewer. *);
  body: string (** The longer description; may be empty. *);
  revisions: revision list (** Every revision, oldest first. *)
}

type reply = {
  thread: thread_no (** The thread replied to. *);
  body: string (** The text, as markdown. *);
  suggestion: string option
    (**
      Replacement text for the thread's lines, if the reply proposes one.
    *)
}

type new_thread_request = {
  path: string (** The file, relative to the repository root. *);
  side: side (** Which side of the diff the lines are on; new if left out. *);
  start: int (** The first line, 1-based. *);
  end_: int (** The last line, inclusive. *);
  body: string (** The first comment, as markdown. *);
  suggestion: string option
    (** Replacement text for the lines, if the comment proposes one. *)
}

(**
  A position in the repository's event log: events are numbered from 1, so 0
  is before the first.
*)
type event_seq = Ids.Event_seq.t

type closed_event = { review: review_id (** The review that was closed. *) }

type batch_event = {
  review: review_id (** The review it was submitted on. *);
  batch: batch (** The batch. *);
  threads: thread list (** The threads the batch touched, as they are now. *)
}

type event = [
    `Revision of revision_event (** The branch moved. *)
  | `Batch of batch_event (** A batch was submitted. *)
  | `Closed of closed_event (** The author closed the review. *)
]

type logged_event = {
  seq: event_seq (** Its position in the log. *);
  event: event (** What happened. *)
}

type event_page = {
  events: logged_event list
    (**
      Events after the position asked for, oldest first; empty when there are
      none yet.
    *);
  as_of: event_seq
    (**
      The position to ask from next: the last event's, or the one asked for
      when there are none.
    *)
}

type draft_request = [
    `Start_thread of new_thread_request
      (** Start a thread on lines of the latest revision. *)
  | `Reply of reply (** Comment on a published thread. *)
  | `Set_state of state_change
      (**
        Move a thread to another state: addressed by the author, resolved or
        reopened by a reviewer.
      *)
]

type draft_action = [
    `Start_thread of thread_start (** Start a thread. *)
  | `Reply of reply (** Comment on a thread. *)
  | `Set_state of state_change (** Move a thread to another state. *)
]

type draft_entry = {
  id: draft_entry_id (** The entry's id, for discarding it. *);
  revision: revision_no
    (**
      The latest revision when it was drafted. A new thread is anchored to
      it; an addressed thread names it as the fix.
    *);
  drafted_at: time (** When it was drafted. *);
  action: draft_action (** What submitting it does. *)
}

type draft = {
  review: review_id (** The review it is on. *);
  author: author (** Whose draft it is. *);
  entries: draft_entry list
    (** The entries, in the order they will be applied. *)
}

type batch_request = {
  verdict: verdict
    (**
      What the batch says about the review as a whole; comment if left out.
    *);
  body: string option (** A note on the review as a whole. *)
}
