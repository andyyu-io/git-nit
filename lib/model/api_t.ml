(* Auto-generated from "api.atd" *)
[@@@ocaml.warning "-27-32-33-35-39"]

(** A moment, as RFC 3339 in UTC. *)
type time = Ids.Time.t

(** A review, unique in the repository; numbered from 1. *)
type review_id = Ids.Review_id.t

(**
  A batch within its review; numbered from 1 in each review, in the order
  they were submitted.
*)
type batch_no = Ids.Batch_no.t

(** The name a person or agent acts under. *)
type author_name = Ids.Author.t

type author_kind = [
    `Person (** A person, at the web page or the CLI. *)
  | `Agent
      (**
        A program acting on its own, such as a coding agent. It says so with
        --agent or GIT_NIT_AGENT=1.
      *)
]

type author = {
  name: author_name (** The name they act under. *);
  kind: author_kind (** Whether they are a person or an agent. *)
}

type verdict_event = {
  review: review_id (** The review it was submitted on. *);
  batch: batch_no
    (**
      The batch it was submitted in: the events of one batch come together.
    *);
  author: author (** Who submitted it. *);
  at: time (** When it was submitted. *)
}

(** A thread within its review; numbered from 1 in each review. *)
type thread_no = Ids.Thread_no.t

type thread_event = {
  review: review_id (** The review it was submitted on. *);
  batch: batch_no
    (**
      The batch it was submitted in: the events of one batch come together.
    *);
  author: author (** Who submitted it. *);
  at: time (** When it was submitted. *);
  thread: thread_no (** The thread that was moved. *)
}

type review_comment_event = {
  review: review_id (** The review it is on. *);
  batch: batch_no option
    (**
      The batch it was submitted in; absent if it was published by itself.
    *);
  author: author (** Who wrote it. *);
  at: time (** When it was published. *);
  body: string (** A comment on the review as a whole, as markdown. *)
}

type review_closed_event = {
  review: review_id (** The review that was closed. *);
  author: author (** Who closed it: its author or a reviewer. *);
  at: time (** When it was closed. *)
}

(**
  A patchset within its review: 1 is the branch when the review was
  requested, and each later number is a new head of the branch.
*)
type patchset_no = Ids.Patchset_no.t

(** A git commit id, in full. *)
type oid = Ids.Oid.t

type patchset = {
  n: patchset_no (** Which patchset this is. *);
  base: oid
    (**
      The merge base of the branch and the review's base branch at this
      patchset: what the Old side shows.
    *);
  head: oid (** The branch head at this patchset: what the New side shows. *);
  seen_at: time (** When git-nit saw the branch move here. *)
}

type patchset_event = {
  review: review_id (** The review whose branch moved. *);
  patchset: patchset (** The new patchset. *)
}

(** A comment on a thread, unique in the repository. *)
type comment_id = Ids.Comment_id.t

type new_comment = {
  id: comment_id (** The comment's id. *);
  body: string (** The text, as markdown. *);
  suggestion: string option
    (**
      Replacement text for the thread's lines, if the comment proposes one.
    *)
}

type comment_event = {
  review: review_id (** The review it was submitted on. *);
  batch: batch_no
    (**
      The batch it was submitted in: the events of one batch come together.
    *);
  author: author (** Who submitted it. *);
  at: time (** When it was submitted. *);
  comment: new_comment (** The new comment. *);
  thread: thread_no (** The thread it is on. *)
}

type watch_event = [
    `Patchset of patchset_event (** The branch moved. *)
  | `Comment of comment_event
      (**
        A comment was added to a thread, which may have started its thread.
      *)
  | `Addressed of thread_event (** The author marked a thread dealt with. *)
  | `Resolved of thread_event (** A reviewer resolved a thread. *)
  | `Reopened of thread_event (** A reviewer reopened a thread. *)
  | `Review_comment of review_comment_event
      (**
        A comment on the review as a whole was published, in a batch or by
        itself.
      *)
  | `Approved of verdict_event (** A reviewer approved the review. *)
  | `Changes_requested of verdict_event (** A reviewer requested changes. *)
  | `Closed of review_closed_event
      (** The author or a reviewer closed the review. *)
]

(** A path with no empty or `.` parts and no slash at its end. *)
type path = Path.t

(** A git blob id, in full: a file's contents. *)
type blob_id = Ids.Blob_id.t

type changed_blobs = {
  old_blob: blob_id (** The file before. *);
  new_blob: blob_id (** The file after. *)
}

type file_blobs = [
    `Added of blob_id (** Only on the new side: its blob there. *)
  | `Deleted of blob_id (** Only on the old side: its blob there. *)
  | `Changed of changed_blobs
      (**
        On both sides, however git describes the change: modified, renamed,
        copied or of another type.
      *)
]

type viewed_file = {
  path: path
    (**
      The path that names the file in the diff: the new one, or the old one
      if it was deleted.
    *);
  blobs: file_blobs (** Its blobs in that diff. *)
}

type viewed_files = {
  review: review_id (** The review. *);
  files: viewed_file list
    (**
      The files you have viewed, the earliest ticked first. A file of a diff
      counts as viewed while its old and new blobs are the ones recorded
      here.
    *)
}

type verdict = [
    `Comment
      (**
        Nothing; the batch only publishes drafts or a comment on the review.
      *)
  | `Approve (** Reviewer only; marks the review approved. *)
  | `Request_changes
      (** Reviewer only; takes an approved review back to open. *)
]

type thread_state = [
    `Open (** Waiting for the author to deal with it. *)
  | `Addressed
      (**
        The author says it is dealt with as of a patchset, and waits for a
        reviewer to resolve or reopen it.
      *)
  | `Resolved (** A reviewer agreed it is done. *)
]

type side = [
    `Old (** The merge base: the code as it was before the branch. *)
  | `New (** The branch head: the code as the branch makes it. *)
]

(** A line of a file; numbered from 1. *)
type line = Ids.Line.t

type current_lines = {
  path: path
    (**
      The file they are in: the thread's own, unless the file was renamed
      since.
    *);
  line_start: line (** The first line. *);
  line_end: line (** The last line, inclusive. *)
}

type anchor = [
    `Current of current_lines
      (**
        The thread's lines are unchanged in the latest patchset, on its side;
        this is where they are there, moved by lines added or removed above
        them and by a rename of their file.
      *)
  | `Modified of current_lines
      (**
        A change since the thread's patchset edited some of its lines,
        removed some or added lines between them; this is where the lines in
        their place are, on its side. Where a change rewrote more than the
        thread's lines, it is a guess.
      *)
  | `Outdated
      (**
        The thread's lines were deleted since its patchset with nothing in
        their place, or that patchset's commit is no longer in the
        repository.
      *)
]

type thread_start = {
  path: path (** The file, relative to the repository root. *);
  side: side (** Which side of the diff the lines are on. *);
  line_start: line (** The first line. *);
  line_end: line (** The last line, inclusive. *);
  quoted: string (** The lines as they were when it was drafted. *);
  body: string (** The first comment, as markdown. *);
  suggestion: string option
    (** Replacement text for the lines, if the comment proposes one. *);
  anchor: anchor
    (**
      Where the lines are in the latest patchset, which may be later than the
      one it was drafted on.
    *)
}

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

type thread_change = {
  thread: thread_no (** The thread. *);
  comments: comment list
    (**
      The comments the batch added, oldest first; the first is what started
      the thread, if the batch did.
    *);
  state: thread_state option
    (** The state the batch moved it to; absent if it moved it to none. *)
}

type thread = {
  review: review_id (** The review it is on. *);
  n: thread_no (** The thread's number in its review. *);
  patchset: patchset_no option
    (**
      The patchset it was started on; absent if it was started on a forge, on
      a commit that is no patchset here.
    *);
  commit: oid
    (** The head it was started on; its lines refer to the diff of that. *);
  path: path (** The file, relative to the repository root. *);
  side: side (** Which side of the diff the lines are on. *);
  line_start: line (** The first line. *);
  line_end: line (** The last line, inclusive. *);
  quoted: string (** The lines as they were when the thread started. *);
  created_by: author (** Who started it. *);
  created_at: time
    (**
      When it was published: when the batch that started it was submitted.
    *);
  anchor: anchor
    (**
      Where the quoted lines are in the latest patchset, and whether they
      changed.
    *);
  state: thread_state (** The state everyone sees, from submitted batches. *);
  valid_transitions: thread_state list
    (**
      The states the viewer may move the thread to with a drafted change: by
      its role and the thread's state, none once the review is closed.
    *);
  addressed_in: patchset_no option
    (** When addressed: the patchset the author says deals with it. *);
  comments: comment list
    (** The comments the viewer can see, oldest first. *)
}

type colour = Ids.Colour.t

type theme_colours = {
  text: colour (** Text, and icons drawn in its colour. *);
  text_muted: colour
    (** Text that matters less, such as dates and line numbers. *);
  background: colour
    (** Behind the page and its panels, and code that did not change. *);
  background_muted: colour
    (** Behind headings, inline code and what the pointer is over. *);
  quote_background: colour (** Behind the lines of code a thread quotes. *);
  border: colour (** Around panels, inputs and files. *);
  border_muted: colour (** Between the items of a list. *);
  accent: colour (** Links, the focus outline and what is selected. *);
  accent_text: colour
    (** Text on the accent, such as the chosen half of a switch. *);
  branch_background: colour (** Behind a branch's name. *);
  success: colour (** Open threads, added files and counts of added lines. *);
  primary_button: colour (** Behind the label of the main button. *);
  primary_button_text: colour (** The label of the main button. *);
  attention: colour
    (** Addressed threads, drafts, modified files and warnings. *);
  done_: colour (** Resolved threads and approvals. *);
  danger: colour
    (**
      Errors, requests for changes, deleted files and counts of deleted
      lines.
    *);
  badge_open: colour (** Behind an open review's state. *);
  badge_approved: colour (** Behind an approved review's state. *);
  badge_closed: colour (** Behind a closed review's state. *);
  badge_text: colour (** A review's state, on its badge. *);
  active_tab: colour (** The line above the tab shown. *);
  added_line: colour (** Behind an added line. *);
  added_line_number: colour (** Behind an added line's number. *);
  added_word: colour (** Behind the words added to a line. *);
  deleted_line: colour (** Behind a deleted line. *);
  deleted_line_number: colour (** Behind a deleted line's number. *);
  deleted_word: colour (** Behind the words deleted from a line. *);
  hunk_header_background: colour (** Behind a hunk's header. *);
  hunk_header_text: colour (** The text of a hunk's header. *);
  app_bar_background: colour (** Behind the bar at the top of the page. *);
  highlighted_line: colour
    (** Behind the number of a line that is linked to or picked. *);
  shadow: colour
    (**
      Shadows under panels, and what dims the page behind the list of keys.
      Drawn mostly transparent.
    *);
  syntax_keyword: colour (** Keywords in code. *);
  syntax_string: colour (** Strings in code. *);
  syntax_comment: colour (** Comments in code. *);
  syntax_function: colour (** Names of functions in code. *);
  syntax_constant: colour
    (** Constants, numbers, properties and labels in code. *);
  syntax_type: colour (** Names of types, modules and parameters in code. *);
  syntax_tag: colour (** Tags in markup. *)
}

type appearance = [ `Light | `Dark ]

type theme = {
  appearance: appearance
    (**
      Whether the page is light or dark, for what the browser draws itself,
      such as scrollbars.
    *);
  colours: theme_colours
}

type themes = {
  light: theme (** Used while the system is set to light: nit.theme.light. *);
  dark: theme (** Used while the system is set to dark: nit.theme.dark. *)
}

type synced_event = {
  review: review_id
    (** The review whose pull request changed on its forge. *)
}

(**
  A symbol in one code index: files read from the same index give the same
  symbol the same number, and another index, even a later one of the same
  commit, numbers its own.
*)
type symbol_id = Ids.Symbol_id.t

type signature = {
  language: string (** As the indexer calls it, such as rust. *);
  text: string
}

type symbol_docs = {
  signature: signature option
    (**
      Absent when the indexer gives none, or writes it in the documentation,
      as scip-typescript does.
    *);
  documentation: string option (** In Markdown. *)
}

(**
  A comment on a review as a whole, within its review; numbered from 1 in
  each review.
*)
type review_comment_no = Ids.Review_comment_no.t

type review_comment = {
  n: review_comment_no (** The comment's number in its review. *);
  author: author (** Who wrote it. *);
  body: string (** The text, as markdown. *);
  batch: batch_no option
    (**
      The batch it was submitted in; absent if it was published by itself.
    *);
  created_at: time (** When it was published. *)
}

(** An entry in someone's draft, unique in the repository. *)
type draft_entry_id = Ids.Draft_entry_id.t

type failed_change = {
  entry: draft_entry_id (** The draft entry it came from. *);
  thread: thread_no (** The thread it was to change. *);
  wanted: thread_state (** The state it was to move the thread to. *);
  reason: string (** Why it failed, for people. *)
}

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

type batch = {
  n: batch_no (** The batch's number in its review. *);
  author: author (** Who submitted it. *);
  verdict: verdict (** What it says about the review as a whole. *);
  comment: review_comment option (** Its comment on the review as a whole. *);
  is_yours: bool (** Whether the viewer submitted it. *);
  dismissed: bool
    (**
      Whether its verdict was dismissed on the forge, which no longer says
      what it was.
    *);
  patchset: patchset_no option
    (**
      The latest patchset when it was submitted; absent if it was submitted
      on a forge, on a commit that is no patchset here or on none.
    *);
  threads: thread_change list
    (**
      What it did to each thread it has comments or state changes on, by
      number.
    *);
  submitted_at: time (** When it was submitted. *)
}

type submitted = {
  batch: batch option
    (**
      The batch the draft became; absent on a pull request if it only changed
      the state of threads, or hasn't been read back from the forge yet.
    *);
  conflicts: conflicting_change list
    (**
      State changes that could not be applied; empty when everything applied.
    *);
  failures: failed_change list
    (**
      State changes that the forge of a pull request didn't make; empty when
      it made all.
    *)
}

type state_change = {
  thread: thread_no (** The thread to change. *);
  state: thread_state (** The state to move it to. *);
  body: string option (** A comment posted with the change, as markdown. *)
}

type serving = { url: string (** Where the web UI is. *) }

type closure = {
  by: author (** Who closed it: its author or a reviewer. *);
  at: time (** When it was closed. *)
}

type review_state = [
    `Open (** Under review. *)
  | `Approved
      (**
        A reviewer approved it. Nothing else happens; the author decides what
        to do next, e.g. open the PR. Still accepts comments.
      *)
  | `Closed of closure
      (**
        The author or a reviewer ended it, and who and when. Accepts nothing
        more.
      *)
]

type pull_request_state = [
    `Open (** It can still be merged. *)
  | `Merged (** It was merged. *)
  | `Closed (** It was closed without being merged. *)
]

type forge_kind = [ `Github (** GitHub. *) ]

type pull_request = {
  forge: forge_kind (** Where it is. *);
  url: string (** Its page there. *);
  number: int (** Its number in its repository. *);
  state: pull_request_state
    (**
      What it was when the forge was last asked. Its review stays open if it
      was merged or closed before the review was opened.
    *);
  created_at: time (** When it was opened there. *)
}

type review_summary = {
  id: review_id (** The review's id. *);
  title: string (** One line saying what the change is. *);
  author: author
    (** Who requested the review; everyone else is a reviewer. *);
  branch: string (** The branch under review. *);
  base: string (** The branch it would merge into, e.g. main. *);
  state: review_state (** Where the review is. *);
  latest_patchset: patchset_no
    (** The newest patchset; new threads go on it. *);
  open_threads: int (** Threads waiting for the author. *);
  addressed_threads: int (** Threads waiting for a reviewer. *);
  created_at: time (** When it was requested. *);
  updated_at: time
    (** When its last patchset, batch, review comment or closing was. *);
  pull_request: pull_request option
    (** The pull request it is a review of, if it isn't of a local branch. *)
}

type review_state_kind = [
    `Open (** Under review. *)
  | `Approved (** A reviewer approved it. *)
  | `Closed (** The author or a reviewer ended it. *)
]

type review_request = {
  title: string;
  body: string (** The description, in markdown; empty if left out. *);
  branch: string (** The branch to review. *);
  base: string option
    (**
      The branch it would merge into; if left out, the default branch of
      origin, or main if git doesn't know one.
    *);
  author: author option
    (**
      Who requests it; the author the server acts as if left out. The page
      names an agent here to request a review on its behalf.
    *)
}

type review_patch = {
  state: review_state_kind option
    (**
      The state to move it to. Only closed can be set; approved comes from a
      verdict.
    *);
  body: string option
    (**
      Its new description, in markdown, in place of the old. Only its author
      can change it.
    *)
}

(**
  Where a page of reviews ends, to ask for the next with. It holds for the
  sort it came from.
*)
type review_cursor = Ids.Review_cursor.t

type review_page = {
  reviews: review_summary list (** In the order asked for. *);
  next: review_cursor option
    (** What to ask for the next page with; absent on the last. *)
}

type review_detail = {
  id: review_id (** The review's id. *);
  title: string (** One line saying what the change is. *);
  author: author
    (** Who requested the review; everyone else is a reviewer. *);
  branch: string (** The branch under review. *);
  base: string (** The branch it would merge into, e.g. main. *);
  state: review_state (** Where the review is. *);
  latest_patchset: patchset_no
    (** The newest patchset; new threads go on it. *);
  open_threads: int (** Threads waiting for the author. *);
  addressed_threads: int (** Threads waiting for a reviewer. *);
  created_at: time (** When it was requested. *);
  updated_at: time
    (** When its last patchset, batch, review comment or closing was. *);
  pull_request: pull_request option
    (** The pull request it is a review of, if it isn't of a local branch. *);
  body: string (** The longer description; may be empty. *);
  patchsets: patchset list (** Every patchset, oldest first. *);
  batches: batch list (** Every submitted batch, oldest first. *);
  comments: review_comment list
    (**
      Every comment on the review as a whole, in a batch or published by
      itself, oldest first.
    *);
  threads: thread list (** Every thread the viewer can see, by number. *);
  verdicts: verdict list
    (**
      The verdicts the viewer may submit a batch with: approve and request
      changes only for reviewers, none once the review is closed.
    *);
  valid_transitions: review_state_kind list
    (**
      The states the viewer may set the review to with a patch: closed while
      it is open or approved, for the author and reviewers alike.
    *)
}

type review_counts = { open_: int; approved: int; closed: int }

type review_comment_request = {
  body: string (** A comment on the review as a whole, as markdown. *)
}

type review_comment_published_event = {
  review: review_id (** The review it is on. *);
  comment: review_comment (** The comment. *)
}

type review = {
  id: review_id (** The review's id. *);
  title: string (** One line saying what the change is. *);
  author: author
    (** Who requested the review; everyone else is a reviewer. *);
  branch: string (** The branch under review. *);
  base: string (** The branch it would merge into, e.g. main. *);
  state: review_state (** Where the review is. *);
  latest_patchset: patchset_no
    (** The newest patchset; new threads go on it. *);
  open_threads: int (** Threads waiting for the author. *);
  addressed_threads: int (** Threads waiting for a reviewer. *);
  created_at: time (** When it was requested. *);
  updated_at: time
    (** When its last patchset, batch, review comment or closing was. *);
  pull_request: pull_request option
    (** The pull request it is a review of, if it isn't of a local branch. *);
  body: string (** The longer description; may be empty. *);
  patchsets: patchset list (** Every patchset, oldest first. *)
}

type repository = {
  common_dir: path
    (**
      The repository's git common dir, as an absolute path: the same from
      each of its worktrees.
    *)
}

type reply = {
  thread: thread_no (** The thread replied to. *);
  body: string (** The text, as markdown. *);
  suggestion: string option
    (**
      Replacement text for the thread's lines, if the reply proposes one.
    *)
}

type problem = {
  error: string option
    (** The error's stable code; absent for a failure that has none. *);
  message: string (** What went wrong, for people. *)
}

type not_checked_out = {
  branch: string option (** A local branch whose head it is. *)
}

type new_thread_request = {
  path: path (** The file, relative to the repository root. *);
  side: side (** Which side of the diff the lines are on; new if left out. *);
  line_start: line (** The first line. *);
  line_end: line (** The last line, inclusive. *);
  body: string (** The first comment, as markdown. *);
  suggestion: string option
    (** Replacement text for the lines, if the comment proposes one. *)
}

type named_key = [
    `Enter | `Escape | `Tab | `Space | `Backspace | `Delete | `Up | `Down
  | `Left | `Right | `Home | `End | `Page_up | `Page_down
]

(**
  A position in the repository's event log: events are numbered from 1, so 0
  is before the first.
*)
type event_seq = Ids.Event_seq.t

type closed_event = {
  review: review_id (** The review that was closed. *);
  closed: closure (** Who closed it and when. *)
}

type batch_event = {
  review: review_id (** The review it was submitted on. *);
  batch: batch (** The batch. *);
  threads: thread list (** The threads the batch touched, as they are now. *)
}

type event = [
    `Patchset of patchset_event (** The branch moved. *)
  | `Batch of batch_event (** A batch was submitted. *)
  | `Review_comment of review_comment_published_event
      (** A comment on the review as a whole was published by itself. *)
  | `Closed of closed_event
      (** The author or a reviewer closed the review. *)
  | `Synced of synced_event
      (** Something was published, edited or deleted on the forge. *)
]

type logged_event = {
  seq: event_seq (** Its position in the log. *);
  event: event (** What happened. *)
}

(** A column of a line; numbered from 1. *)
type col = Ids.Col.t

type code_position = {
  line: line;
  character: col
    (**
      In UTF-16 code units, or what `git nit index` was told to count in.
    *)
}

type code_range = {
  start: code_position;
  end_: code_position (** Just after the last character. *)
}

type location = {
  path: path (** From the repository's root. *);
  range: code_range
}

type known_name = {
  range: code_range;
  symbols: symbol_id list
    (**
      What it is a name of, by number, each once: often one symbol, or
      several, such as a type and a value.
    *)
}

type key_name = [
    `Char of string
      (**
        The one character the key types, as the keyboard layout gives it with
        shift: J is shift and j, ? is shift and /.
      *)
  | `Named of named_key (** A key that types no character. *)
]

type key_action = [
    `Next_file (** Scroll to the next file of the diff. *)
  | `Previous_file (** Scroll to the previous file of the diff. *)
  | `Next_hunk (** Scroll to the next hunk of the diff. *)
  | `Previous_hunk (** Scroll to the previous hunk of the diff. *)
  | `Toggle_file
      (** Collapse the file at the top of the screen, or expand it. *)
  | `Toggle_viewed
      (**
        Tick the file at the top of the screen viewed, or untick it, where
        the diff offers it.
      *)
  | `Filter_files (** Move the cursor to the file filter. *)
  | `Conversation_tab (** Show the review's Conversation tab. *)
  | `Commits_tab (** Show the review's Commits tab. *)
  | `Files_tab (** Show the review's Files changed tab. *)
  | `Help (** Show or hide the list of keys. *)
]

type key = {
  name: key_name (** The key pressed. *);
  ctrl: bool (** Whether control is held. *);
  alt: bool (** Whether alt (option) is held. *);
  shift: bool
    (**
      Whether shift is held. Only for named keys: a character says itself
      whether it needs shift.
    *);
  meta: bool (** Whether meta (command, the Windows key) is held. *)
}

type key_binding = {
  action: key_action (** What the key does. *);
  key: key
    (** The key that does it: the default, or the one git config sets. *)
}

type keymap = {
  bindings: key_binding list
    (**
      One binding for every action, in the order the help lists them; no two
      share a key.
    *)
}

type indexing = {
  worktree: path (** Its root, as an absolute path. *);
  command: string;
  started_at: time
}

type index_failure = {
  problem: problem;
  log_file: path
    (**
      Has what the command printed, as an absolute path, until another runs.
    *)
}

type file_error = {
  path: path (** From the repository's root. *);
  message: string
}

type index_errors = {
  files: int (** How many files the index covers. *);
  files_with_errors: int;
  first: file_error
    (** The first error of the first file with one, by path. *)
}

type index_command_source = {
  source: path
    (**
      The root of the worktree whose .git-nit it is, as an absolute path:
      where to answer whether it may run.
    *);
  command: string (** What index.command says to run. *)
}

type index_checkout = {
  worktree: path (** Its root, as an absolute path. *);
  command: string (** What .git-nit or git config says to run. *)
}

type index_state = [
    `Indexed
  | `Indexed_with_errors of index_errors
      (**
        It has an index, but its indexer found errors in files, so names may
        be missing.
      *)
  | `Indexing of indexing (** The command is running on it. *)
  | `Queued of index_checkout
      (** serve will run the command on it when it next can. *)
  | `Uncommitted_changes of index_checkout
      (**
        serve waits until files git tracks have no changes in the worktree.
      *)
  | `Not_allowed of index_command_source
      (** Nobody has said whether the command may run. *)
  | `Denied of index_command_source
      (** Someone said the command may not run. *)
  | `Failed of index_failure
      (**
        The command ran on it, and serve won't run it again until it
        restarts.
      *)
  | `Unreadable of problem
      (** The command, or whether it may run, can't be read. *)
  | `Not_checked_out of not_checked_out
      (**
        serve runs the command only in a worktree that has the commit checked
        out.
      *)
  | `Not_followed
      (**
        A worktree has it checked out, but it isn't the head of an open or
        approved review's branch, and nobody is viewing it.
      *)
  | `No_command
      (**
        Its .git-nit sets none, or neither it nor the worktree serve runs in
        has a .git-nit and git config sets none.
      *)
]

type file_mode = [
    `Regular (** A plain file. *)
  | `Executable (** A file with its executable bit set. *)
  | `Symlink (** A symbolic link; its contents are its target. *)
  | `Submodule
      (** A commit of another repository; its id is a commit, not a blob. *)
]

type file_version = {
  path: path (** The file, relative to the repository root. *);
  blob: blob_id (** Its contents, to fetch from /api/blobs. *);
  mode: file_mode (** What kind of file it is. *);
  language: string option
    (**
      The language .gitattributes gives it with linguist-language, as written
      there, such as C++; absent when it gives none.
    *)
}

type file_status = [
    `Added (** Only on the new side. *)
  | `Deleted (** Only on the old side. *)
  | `Modified (** On both sides, at the same path. *)
  | `Renamed (** Moved to another path, perhaps with changes. *)
  | `Copied (** Copied from a file that is still there. *)
  | `Type_changed
      (** Became another kind of file, e.g. a file became a symlink. *)
]

type file_names = {
  indexed_at: time
    (**
      When the commit was indexed, which tells the index from a later one of
      the same commit.
    *);
  names: known_name list (** By position, each range once. *)
}

type file_changes = [
    `Text of string
      (**
        The file's unified diff as git diff -U3 prints it, from its first
        \@\@ hunk header on; empty when only the path or mode changed.
      *)
  | `Binary (** Git found the contents binary, so there are no lines. *)
]

type file_diff = {
  status: file_status (** How the file changed. *);
  old: file_version option (** The file before; absent when it was added. *);
  new_: file_version option
    (** The file after; absent when it was deleted. *);
  similarity: int option
    (**
      For a rename or copy, how alike the two files are, as a percentage.
    *);
  changes: file_changes (** What changed in the contents. *);
  generated: bool
    (**
      Whether .gitattributes marks the file, by its new path or that of a
      deleted one, with linguist-generated; absent when it doesn't.
    *)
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
      (** Start a thread on lines of the latest patchset. *)
  | `Reply of reply (** Comment on a published thread. *)
  | `Set_state of state_change
      (**
        Move a thread to another state: addressed by the author, resolved or
        reopened by a reviewer.
      *)
]

type draft_entry_patch = {
  body: string
    (**
      The entry's new text, as markdown, in place of the old. A state change
      without a comment gets one.
    *)
}

type draft_action = [
    `Start_thread of thread_start (** Start a thread. *)
  | `Reply of reply (** Comment on a thread. *)
  | `Set_state of state_change (** Move a thread to another state. *)
]

type draft_entry = {
  id: draft_entry_id (** The entry's id, for editing or discarding it. *);
  patchset: patchset_no
    (**
      The latest patchset when it was drafted. A new thread is anchored to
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

type diff = {
  from_: oid (** The old side. *);
  to_: oid (** The new side. *);
  files: file_diff list
    (**
      Each file that differs, in git's order: by path, the new path for a
      rename.
    *)
}

type commit = {
  oid: oid (** The commit. *);
  parents: oid list (** Its parents, first parent first. *);
  author: string
    (**
      Who wrote it, as git records the author's name; not a git-nit author.
    *);
  authored_at: time (** When git says it was written. *);
  subject: string (** The first line of its message. *);
  body: string (** The rest of its message; empty when there is none. *)
}

type commented = {
  comment: review_comment option
    (**
      The comment; absent if it was published on a pull request's forge and
      hasn't been read back from it yet.
    *)
}

(** Where a page of branches ends, to ask for the next with. *)
type branch_cursor = Ids.Branch_cursor.t

type branch_comparison = {
  base: string
    (**
      The branch compared with: the base of the branch's live review, or else
      the default base.
    *);
  ahead: int (** Commits on the branch that aren't on the base. *);
  behind: int (** Commits on the base that aren't on the branch. *)
}

type branch = {
  name: string (** The branch's name, without refs/heads/. *);
  head: commit (** The commit it points at. *);
  compared: branch_comparison option
    (**
      How it compares with its base; absent when the base branch doesn't
      exist.
    *);
  review: review_id option
    (** The review open or approved on it, if there is one. *)
}

type branch_page = {
  branches: branch list (** In the order asked for. *);
  next: branch_cursor option
    (** What to ask for the next page with; absent on the last. *)
}

type branch_detail = {
  name: string (** The branch's name, without refs/heads/. *);
  head: commit (** The commit it points at. *);
  compared: branch_comparison option
    (**
      How it compares with its base; absent when the base branch doesn't
      exist.
    *);
  review: review_id option
    (** The review open or approved on it, if there is one. *);
  commits: commit list option
    (**
      The commits on it that aren't on its base, oldest first; absent when
      the base branch doesn't exist.
    *)
}

type batched = {
  review: review_id (** The review it was submitted on. *);
  batch: batch_no
    (**
      The batch it was submitted in: the events of one batch come together.
    *);
  author: author (** Who submitted it. *);
  at: time (** When it was submitted. *)
}

type batch_request = {
  verdict: verdict
    (**
      What the batch says about the review as a whole; comment if left out.
    *);
  body: string option (** A comment on the review as a whole. *)
}
