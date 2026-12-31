(* Auto-generated from "api.atd" *)
[@@@ocaml.warning "-27-32-33-35-39"]

(** A moment, as RFC 3339 in UTC. *)
type time = Api_t.time

(** A review, unique in the repository; numbered from 1. *)
type review_id = Api_t.review_id

(**
  A batch within its review; numbered from 1 in each review, in the order
  they were submitted.
*)
type batch_no = Api_t.batch_no

(** The name a person or agent acts under. *)
type author_name = Api_t.author_name

type author_kind = Api_t.author_kind

type author = Api_t.author = {
  name: author_name (** The name they act under. *);
  kind: author_kind (** Whether they are a person or an agent. *)
}

type verdict_event = Api_t.verdict_event = {
  review: review_id (** The review it was submitted on. *);
  batch: batch_no
    (**
      The batch it was submitted in: the events of one batch come together.
    *);
  author: author (** Who submitted it. *);
  at: time (** When it was submitted. *)
}

(** A thread within its review; numbered from 1 in each review. *)
type thread_no = Api_t.thread_no

type thread_event = Api_t.thread_event = {
  review: review_id (** The review it was submitted on. *);
  batch: batch_no
    (**
      The batch it was submitted in: the events of one batch come together.
    *);
  author: author (** Who submitted it. *);
  at: time (** When it was submitted. *);
  thread: thread_no (** The thread that was moved. *)
}

type review_comment_event = Api_t.review_comment_event = {
  review: review_id (** The review it is on. *);
  batch: batch_no option
    (**
      The batch it was submitted in; absent if it was published by itself.
    *);
  author: author (** Who wrote it. *);
  at: time (** When it was published. *);
  body: string (** A comment on the review as a whole, as markdown. *)
}

type review_closed_event = Api_t.review_closed_event = {
  review: review_id (** The review that was closed. *);
  author: author (** Who closed it: its author or a reviewer. *);
  at: time (** When it was closed. *)
}

(**
  A patchset within its review: 1 is the branch when the review was
  requested, and each later number is a new head of the branch.
*)
type patchset_no = Api_t.patchset_no

(** A git commit id, in full. *)
type oid = Api_t.oid

type patchset = Api_t.patchset = {
  n: patchset_no (** Which patchset this is. *);
  base: oid
    (**
      The merge base of the branch and the review's base branch at this
      patchset: what the Old side shows.
    *);
  head: oid (** The branch head at this patchset: what the New side shows. *);
  seen_at: time (** When git-nit saw the branch move here. *)
}

type patchset_event = Api_t.patchset_event = {
  review: review_id (** The review whose branch moved. *);
  patchset: patchset (** The new patchset. *)
}

(** A comment on a thread, unique in the repository. *)
type comment_id = Api_t.comment_id

type new_comment = Api_t.new_comment = {
  id: comment_id (** The comment's id. *);
  body: string (** The text, as markdown. *);
  suggestion: string option
    (**
      Replacement text for the thread's lines, if the comment proposes one.
    *)
}

type comment_event = Api_t.comment_event = {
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

type watch_event = Api_t.watch_event

(** A path with no empty or `.` parts and no slash at its end. *)
type path = Api_t.path

(** A git blob id, in full: a file's contents. *)
type blob_id = Api_t.blob_id

type changed_blobs = Api_t.changed_blobs = {
  old_blob: blob_id (** The file before. *);
  new_blob: blob_id (** The file after. *)
}

type file_blobs = Api_t.file_blobs

type viewed_file = Api_t.viewed_file = {
  path: path
    (**
      The path that names the file in the diff: the new one, or the old one
      if it was deleted.
    *);
  blobs: file_blobs (** Its blobs in that diff. *)
}

type viewed_files = Api_t.viewed_files = {
  review: review_id (** The review. *);
  files: viewed_file list
    (**
      The files you have viewed, the earliest ticked first. A file of a diff
      counts as viewed while its old and new blobs are the ones recorded
      here.
    *)
}

type verdict = Api_t.verdict

type thread_state = Api_t.thread_state

type side = Api_t.side

(** A line of a file; numbered from 1. *)
type line = Api_t.line

type current_lines = Api_t.current_lines = {
  path: path
    (**
      The file they are in: the thread's own, unless the file was renamed
      since.
    *);
  line_start: line (** The first line. *);
  line_end: line (** The last line, inclusive. *)
}

type anchor = Api_t.anchor

type thread_start = Api_t.thread_start = {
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

type comment = Api_t.comment = {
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

type thread_change = Api_t.thread_change = {
  thread: thread_no (** The thread. *);
  comments: comment list
    (**
      The comments the batch added, oldest first; the first is what started
      the thread, if the batch did.
    *);
  state: thread_state option
    (** The state the batch moved it to; absent if it moved it to none. *)
}

type thread = Api_t.thread = {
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

type colour = Api_t.colour

type theme_colours = Api_t.theme_colours = {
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

type appearance = Api_t.appearance

type theme = Api_t.theme = {
  appearance: appearance
    (**
      Whether the page is light or dark, for what the browser draws itself,
      such as scrollbars.
    *);
  colours: theme_colours
}

type themes = Api_t.themes = {
  light: theme (** Used while the system is set to light: nit.theme.light. *);
  dark: theme (** Used while the system is set to dark: nit.theme.dark. *)
}

type synced_event = Api_t.synced_event = {
  review: review_id
    (** The review whose pull request changed on its forge. *)
}

(**
  A symbol in one code index: files read from the same index give the same
  symbol the same number, and another index, even a later one of the same
  commit, numbers its own.
*)
type symbol_id = Api_t.symbol_id

type signature = Api_t.signature = {
  language: string (** As the indexer calls it, such as rust. *);
  text: string
}

type symbol_docs = Api_t.symbol_docs = {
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
type review_comment_no = Api_t.review_comment_no

type review_comment = Api_t.review_comment = {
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
type draft_entry_id = Api_t.draft_entry_id

type failed_change = Api_t.failed_change = {
  entry: draft_entry_id (** The draft entry it came from. *);
  thread: thread_no (** The thread it was to change. *);
  wanted: thread_state (** The state it was to move the thread to. *);
  reason: string (** Why it failed, for people. *)
}

type conflicting_change = Api_t.conflicting_change = {
  entry: draft_entry_id (** The draft entry it came from. *);
  thread: thread_no (** The thread. *);
  wanted: thread_state (** The state the entry asked for. *);
  found: thread_state (** The state the thread was in at submit. *);
  conflicted_with: author
    (**
      Who made the latest change to the thread: the one this conflicts with.
    *)
}

type batch = Api_t.batch = {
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

type submitted = Api_t.submitted = {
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

type state_change = Api_t.state_change = {
  thread: thread_no (** The thread to change. *);
  state: thread_state (** The state to move it to. *);
  body: string option (** A comment posted with the change, as markdown. *)
}

type serving = Api_t.serving = { url: string (** Where the web UI is. *) }

type closure = Api_t.closure = {
  by: author (** Who closed it: its author or a reviewer. *);
  at: time (** When it was closed. *)
}

type review_state = Api_t.review_state

type pull_request_state = Api_t.pull_request_state

type forge_kind = Api_t.forge_kind

type pull_request = Api_t.pull_request = {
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

type review_summary = Api_t.review_summary = {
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

type review_state_kind = Api_t.review_state_kind

type review_request = Api_t.review_request = {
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

type review_patch = Api_t.review_patch = {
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
type review_cursor = Api_t.review_cursor

type review_page = Api_t.review_page = {
  reviews: review_summary list (** In the order asked for. *);
  next: review_cursor option
    (** What to ask for the next page with; absent on the last. *)
}

type review_detail = Api_t.review_detail = {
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

type review_counts = Api_t.review_counts = {
  open_: int;
  approved: int;
  closed: int
}

type review_comment_request = Api_t.review_comment_request = {
  body: string (** A comment on the review as a whole, as markdown. *)
}

type review_comment_published_event = Api_t.review_comment_published_event = {
  review: review_id (** The review it is on. *);
  comment: review_comment (** The comment. *)
}

type review = Api_t.review = {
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

type repository = Api_t.repository = {
  common_dir: path
    (**
      The repository's git common dir, as an absolute path: the same from
      each of its worktrees.
    *)
}

type reply = Api_t.reply = {
  thread: thread_no (** The thread replied to. *);
  body: string (** The text, as markdown. *);
  suggestion: string option
    (**
      Replacement text for the thread's lines, if the reply proposes one.
    *)
}

type problem = Api_t.problem = {
  error: string option
    (** The error's stable code; absent for a failure that has none. *);
  message: string (** What went wrong, for people. *)
}

type not_checked_out = Api_t.not_checked_out = {
  branch: string option (** A local branch whose head it is. *)
}

type new_thread_request = Api_t.new_thread_request = {
  path: path (** The file, relative to the repository root. *);
  side: side (** Which side of the diff the lines are on; new if left out. *);
  line_start: line (** The first line. *);
  line_end: line (** The last line, inclusive. *);
  body: string (** The first comment, as markdown. *);
  suggestion: string option
    (** Replacement text for the lines, if the comment proposes one. *)
}

type named_key = Api_t.named_key

(**
  A position in the repository's event log: events are numbered from 1, so 0
  is before the first.
*)
type event_seq = Api_t.event_seq

type closed_event = Api_t.closed_event = {
  review: review_id (** The review that was closed. *);
  closed: closure (** Who closed it and when. *)
}

type batch_event = Api_t.batch_event = {
  review: review_id (** The review it was submitted on. *);
  batch: batch (** The batch. *);
  threads: thread list (** The threads the batch touched, as they are now. *)
}

type event = Api_t.event

type logged_event = Api_t.logged_event = {
  seq: event_seq (** Its position in the log. *);
  event: event (** What happened. *)
}

(** A column of a line; numbered from 1. *)
type col = Api_t.col

type code_position = Api_t.code_position = {
  line: line;
  character: col
    (**
      In UTF-16 code units, or what `git nit index` was told to count in.
    *)
}

type code_range = Api_t.code_range = {
  start: code_position;
  end_: code_position (** Just after the last character. *)
}

type location = Api_t.location = {
  path: path (** From the repository's root. *);
  range: code_range
}

type known_name = Api_t.known_name = {
  range: code_range;
  symbols: symbol_id list
    (**
      What it is a name of, by number, each once: often one symbol, or
      several, such as a type and a value.
    *)
}

type key_name = Api_t.key_name

type key_action = Api_t.key_action

type key = Api_t.key = {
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

type key_binding = Api_t.key_binding = {
  action: key_action (** What the key does. *);
  key: key
    (** The key that does it: the default, or the one git config sets. *)
}

type keymap = Api_t.keymap = {
  bindings: key_binding list
    (**
      One binding for every action, in the order the help lists them; no two
      share a key.
    *)
}

type indexing = Api_t.indexing = {
  worktree: path (** Its root, as an absolute path. *);
  command: string;
  started_at: time
}

type index_failure = Api_t.index_failure = {
  problem: problem;
  log_file: path
    (**
      Has what the command printed, as an absolute path, until another runs.
    *)
}

type file_error = Api_t.file_error = {
  path: path (** From the repository's root. *);
  message: string
}

type index_errors = Api_t.index_errors = {
  files: int (** How many files the index covers. *);
  files_with_errors: int;
  first: file_error
    (** The first error of the first file with one, by path. *)
}

type index_command_source = Api_t.index_command_source = {
  source: path
    (**
      The root of the worktree whose .git-nit it is, as an absolute path:
      where to answer whether it may run.
    *);
  command: string (** What index.command says to run. *)
}

type index_checkout = Api_t.index_checkout = {
  worktree: path (** Its root, as an absolute path. *);
  command: string (** What .git-nit or git config says to run. *)
}

type index_state = Api_t.index_state

type file_mode = Api_t.file_mode

type file_version = Api_t.file_version = {
  path: path (** The file, relative to the repository root. *);
  blob: blob_id (** Its contents, to fetch from /api/blobs. *);
  mode: file_mode (** What kind of file it is. *);
  language: string option
    (**
      The language .gitattributes gives it with linguist-language, as written
      there, such as C++; absent when it gives none.
    *)
}

type file_status = Api_t.file_status

type file_names = Api_t.file_names = {
  indexed_at: time
    (**
      When the commit was indexed, which tells the index from a later one of
      the same commit.
    *);
  names: known_name list (** By position, each range once. *)
}

type file_changes = Api_t.file_changes

type file_diff = Api_t.file_diff = {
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

type event_page = Api_t.event_page = {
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

type draft_request = Api_t.draft_request

type draft_entry_patch = Api_t.draft_entry_patch = {
  body: string
    (**
      The entry's new text, as markdown, in place of the old. A state change
      without a comment gets one.
    *)
}

type draft_action = Api_t.draft_action

type draft_entry = Api_t.draft_entry = {
  id: draft_entry_id (** The entry's id, for editing or discarding it. *);
  patchset: patchset_no
    (**
      The latest patchset when it was drafted. A new thread is anchored to
      it; an addressed thread names it as the fix.
    *);
  drafted_at: time (** When it was drafted. *);
  action: draft_action (** What submitting it does. *)
}

type draft = Api_t.draft = {
  review: review_id (** The review it is on. *);
  author: author (** Whose draft it is. *);
  entries: draft_entry list
    (** The entries, in the order they will be applied. *)
}

type diff = Api_t.diff = {
  from_: oid (** The old side. *);
  to_: oid (** The new side. *);
  files: file_diff list
    (**
      Each file that differs, in git's order: by path, the new path for a
      rename.
    *)
}

type commit = Api_t.commit = {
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

type commented = Api_t.commented = {
  comment: review_comment option
    (**
      The comment; absent if it was published on a pull request's forge and
      hasn't been read back from it yet.
    *)
}

(** Where a page of branches ends, to ask for the next with. *)
type branch_cursor = Api_t.branch_cursor

type branch_comparison = Api_t.branch_comparison = {
  base: string
    (**
      The branch compared with: the base of the branch's live review, or else
      the default base.
    *);
  ahead: int (** Commits on the branch that aren't on the base. *);
  behind: int (** Commits on the base that aren't on the branch. *)
}

type branch = Api_t.branch = {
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

type branch_page = Api_t.branch_page = {
  branches: branch list (** In the order asked for. *);
  next: branch_cursor option
    (** What to ask for the next page with; absent on the last. *)
}

type branch_detail = Api_t.branch_detail = {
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

type batched = Api_t.batched = {
  review: review_id (** The review it was submitted on. *);
  batch: batch_no
    (**
      The batch it was submitted in: the events of one batch come together.
    *);
  author: author (** Who submitted it. *);
  at: time (** When it was submitted. *)
}

type batch_request = Api_t.batch_request = {
  verdict: verdict
    (**
      What the batch says about the review as a whole; comment if left out.
    *);
  body: string option (** A comment on the review as a whole. *)
}

val write_time :
  Buffer.t -> time -> unit
  (** Output a JSON value of type {!type:time}. *)

val string_of_time :
  ?len:int -> time -> string
  (** Serialize a value of type {!type:time}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_time :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> time
  (** Input JSON data of type {!type:time}. *)

val time_of_string :
  string -> time
  (** Deserialize JSON data of type {!type:time}. *)

val write_review_id :
  Buffer.t -> review_id -> unit
  (** Output a JSON value of type {!type:review_id}. *)

val string_of_review_id :
  ?len:int -> review_id -> string
  (** Serialize a value of type {!type:review_id}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_review_id :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> review_id
  (** Input JSON data of type {!type:review_id}. *)

val review_id_of_string :
  string -> review_id
  (** Deserialize JSON data of type {!type:review_id}. *)

val write_batch_no :
  Buffer.t -> batch_no -> unit
  (** Output a JSON value of type {!type:batch_no}. *)

val string_of_batch_no :
  ?len:int -> batch_no -> string
  (** Serialize a value of type {!type:batch_no}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_batch_no :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> batch_no
  (** Input JSON data of type {!type:batch_no}. *)

val batch_no_of_string :
  string -> batch_no
  (** Deserialize JSON data of type {!type:batch_no}. *)

val write_author_name :
  Buffer.t -> author_name -> unit
  (** Output a JSON value of type {!type:author_name}. *)

val string_of_author_name :
  ?len:int -> author_name -> string
  (** Serialize a value of type {!type:author_name}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_author_name :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> author_name
  (** Input JSON data of type {!type:author_name}. *)

val author_name_of_string :
  string -> author_name
  (** Deserialize JSON data of type {!type:author_name}. *)

val write_author_kind :
  Buffer.t -> author_kind -> unit
  (** Output a JSON value of type {!type:author_kind}. *)

val string_of_author_kind :
  ?len:int -> author_kind -> string
  (** Serialize a value of type {!type:author_kind}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_author_kind :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> author_kind
  (** Input JSON data of type {!type:author_kind}. *)

val author_kind_of_string :
  string -> author_kind
  (** Deserialize JSON data of type {!type:author_kind}. *)

val write_author :
  Buffer.t -> author -> unit
  (** Output a JSON value of type {!type:author}. *)

val string_of_author :
  ?len:int -> author -> string
  (** Serialize a value of type {!type:author}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_author :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> author
  (** Input JSON data of type {!type:author}. *)

val author_of_string :
  string -> author
  (** Deserialize JSON data of type {!type:author}. *)

val write_verdict_event :
  Buffer.t -> verdict_event -> unit
  (** Output a JSON value of type {!type:verdict_event}. *)

val string_of_verdict_event :
  ?len:int -> verdict_event -> string
  (** Serialize a value of type {!type:verdict_event}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_verdict_event :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> verdict_event
  (** Input JSON data of type {!type:verdict_event}. *)

val verdict_event_of_string :
  string -> verdict_event
  (** Deserialize JSON data of type {!type:verdict_event}. *)

val write_thread_no :
  Buffer.t -> thread_no -> unit
  (** Output a JSON value of type {!type:thread_no}. *)

val string_of_thread_no :
  ?len:int -> thread_no -> string
  (** Serialize a value of type {!type:thread_no}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_thread_no :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> thread_no
  (** Input JSON data of type {!type:thread_no}. *)

val thread_no_of_string :
  string -> thread_no
  (** Deserialize JSON data of type {!type:thread_no}. *)

val write_thread_event :
  Buffer.t -> thread_event -> unit
  (** Output a JSON value of type {!type:thread_event}. *)

val string_of_thread_event :
  ?len:int -> thread_event -> string
  (** Serialize a value of type {!type:thread_event}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_thread_event :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> thread_event
  (** Input JSON data of type {!type:thread_event}. *)

val thread_event_of_string :
  string -> thread_event
  (** Deserialize JSON data of type {!type:thread_event}. *)

val write_review_comment_event :
  Buffer.t -> review_comment_event -> unit
  (** Output a JSON value of type {!type:review_comment_event}. *)

val string_of_review_comment_event :
  ?len:int -> review_comment_event -> string
  (** Serialize a value of type {!type:review_comment_event}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_review_comment_event :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> review_comment_event
  (** Input JSON data of type {!type:review_comment_event}. *)

val review_comment_event_of_string :
  string -> review_comment_event
  (** Deserialize JSON data of type {!type:review_comment_event}. *)

val write_review_closed_event :
  Buffer.t -> review_closed_event -> unit
  (** Output a JSON value of type {!type:review_closed_event}. *)

val string_of_review_closed_event :
  ?len:int -> review_closed_event -> string
  (** Serialize a value of type {!type:review_closed_event}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_review_closed_event :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> review_closed_event
  (** Input JSON data of type {!type:review_closed_event}. *)

val review_closed_event_of_string :
  string -> review_closed_event
  (** Deserialize JSON data of type {!type:review_closed_event}. *)

val write_patchset_no :
  Buffer.t -> patchset_no -> unit
  (** Output a JSON value of type {!type:patchset_no}. *)

val string_of_patchset_no :
  ?len:int -> patchset_no -> string
  (** Serialize a value of type {!type:patchset_no}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_patchset_no :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> patchset_no
  (** Input JSON data of type {!type:patchset_no}. *)

val patchset_no_of_string :
  string -> patchset_no
  (** Deserialize JSON data of type {!type:patchset_no}. *)

val write_oid :
  Buffer.t -> oid -> unit
  (** Output a JSON value of type {!type:oid}. *)

val string_of_oid :
  ?len:int -> oid -> string
  (** Serialize a value of type {!type:oid}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_oid :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> oid
  (** Input JSON data of type {!type:oid}. *)

val oid_of_string :
  string -> oid
  (** Deserialize JSON data of type {!type:oid}. *)

val write_patchset :
  Buffer.t -> patchset -> unit
  (** Output a JSON value of type {!type:patchset}. *)

val string_of_patchset :
  ?len:int -> patchset -> string
  (** Serialize a value of type {!type:patchset}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_patchset :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> patchset
  (** Input JSON data of type {!type:patchset}. *)

val patchset_of_string :
  string -> patchset
  (** Deserialize JSON data of type {!type:patchset}. *)

val write_patchset_event :
  Buffer.t -> patchset_event -> unit
  (** Output a JSON value of type {!type:patchset_event}. *)

val string_of_patchset_event :
  ?len:int -> patchset_event -> string
  (** Serialize a value of type {!type:patchset_event}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_patchset_event :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> patchset_event
  (** Input JSON data of type {!type:patchset_event}. *)

val patchset_event_of_string :
  string -> patchset_event
  (** Deserialize JSON data of type {!type:patchset_event}. *)

val write_comment_id :
  Buffer.t -> comment_id -> unit
  (** Output a JSON value of type {!type:comment_id}. *)

val string_of_comment_id :
  ?len:int -> comment_id -> string
  (** Serialize a value of type {!type:comment_id}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_comment_id :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> comment_id
  (** Input JSON data of type {!type:comment_id}. *)

val comment_id_of_string :
  string -> comment_id
  (** Deserialize JSON data of type {!type:comment_id}. *)

val write_new_comment :
  Buffer.t -> new_comment -> unit
  (** Output a JSON value of type {!type:new_comment}. *)

val string_of_new_comment :
  ?len:int -> new_comment -> string
  (** Serialize a value of type {!type:new_comment}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_new_comment :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> new_comment
  (** Input JSON data of type {!type:new_comment}. *)

val new_comment_of_string :
  string -> new_comment
  (** Deserialize JSON data of type {!type:new_comment}. *)

val write_comment_event :
  Buffer.t -> comment_event -> unit
  (** Output a JSON value of type {!type:comment_event}. *)

val string_of_comment_event :
  ?len:int -> comment_event -> string
  (** Serialize a value of type {!type:comment_event}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_comment_event :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> comment_event
  (** Input JSON data of type {!type:comment_event}. *)

val comment_event_of_string :
  string -> comment_event
  (** Deserialize JSON data of type {!type:comment_event}. *)

val write_watch_event :
  Buffer.t -> watch_event -> unit
  (** Output a JSON value of type {!type:watch_event}. *)

val string_of_watch_event :
  ?len:int -> watch_event -> string
  (** Serialize a value of type {!type:watch_event}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_watch_event :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> watch_event
  (** Input JSON data of type {!type:watch_event}. *)

val watch_event_of_string :
  string -> watch_event
  (** Deserialize JSON data of type {!type:watch_event}. *)

val write_path :
  Buffer.t -> path -> unit
  (** Output a JSON value of type {!type:path}. *)

val string_of_path :
  ?len:int -> path -> string
  (** Serialize a value of type {!type:path}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_path :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> path
  (** Input JSON data of type {!type:path}. *)

val path_of_string :
  string -> path
  (** Deserialize JSON data of type {!type:path}. *)

val write_blob_id :
  Buffer.t -> blob_id -> unit
  (** Output a JSON value of type {!type:blob_id}. *)

val string_of_blob_id :
  ?len:int -> blob_id -> string
  (** Serialize a value of type {!type:blob_id}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_blob_id :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> blob_id
  (** Input JSON data of type {!type:blob_id}. *)

val blob_id_of_string :
  string -> blob_id
  (** Deserialize JSON data of type {!type:blob_id}. *)

val write_changed_blobs :
  Buffer.t -> changed_blobs -> unit
  (** Output a JSON value of type {!type:changed_blobs}. *)

val string_of_changed_blobs :
  ?len:int -> changed_blobs -> string
  (** Serialize a value of type {!type:changed_blobs}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_changed_blobs :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> changed_blobs
  (** Input JSON data of type {!type:changed_blobs}. *)

val changed_blobs_of_string :
  string -> changed_blobs
  (** Deserialize JSON data of type {!type:changed_blobs}. *)

val write_file_blobs :
  Buffer.t -> file_blobs -> unit
  (** Output a JSON value of type {!type:file_blobs}. *)

val string_of_file_blobs :
  ?len:int -> file_blobs -> string
  (** Serialize a value of type {!type:file_blobs}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_file_blobs :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> file_blobs
  (** Input JSON data of type {!type:file_blobs}. *)

val file_blobs_of_string :
  string -> file_blobs
  (** Deserialize JSON data of type {!type:file_blobs}. *)

val write_viewed_file :
  Buffer.t -> viewed_file -> unit
  (** Output a JSON value of type {!type:viewed_file}. *)

val string_of_viewed_file :
  ?len:int -> viewed_file -> string
  (** Serialize a value of type {!type:viewed_file}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_viewed_file :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> viewed_file
  (** Input JSON data of type {!type:viewed_file}. *)

val viewed_file_of_string :
  string -> viewed_file
  (** Deserialize JSON data of type {!type:viewed_file}. *)

val write_viewed_files :
  Buffer.t -> viewed_files -> unit
  (** Output a JSON value of type {!type:viewed_files}. *)

val string_of_viewed_files :
  ?len:int -> viewed_files -> string
  (** Serialize a value of type {!type:viewed_files}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_viewed_files :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> viewed_files
  (** Input JSON data of type {!type:viewed_files}. *)

val viewed_files_of_string :
  string -> viewed_files
  (** Deserialize JSON data of type {!type:viewed_files}. *)

val write_verdict :
  Buffer.t -> verdict -> unit
  (** Output a JSON value of type {!type:verdict}. *)

val string_of_verdict :
  ?len:int -> verdict -> string
  (** Serialize a value of type {!type:verdict}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_verdict :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> verdict
  (** Input JSON data of type {!type:verdict}. *)

val verdict_of_string :
  string -> verdict
  (** Deserialize JSON data of type {!type:verdict}. *)

val write_thread_state :
  Buffer.t -> thread_state -> unit
  (** Output a JSON value of type {!type:thread_state}. *)

val string_of_thread_state :
  ?len:int -> thread_state -> string
  (** Serialize a value of type {!type:thread_state}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_thread_state :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> thread_state
  (** Input JSON data of type {!type:thread_state}. *)

val thread_state_of_string :
  string -> thread_state
  (** Deserialize JSON data of type {!type:thread_state}. *)

val write_side :
  Buffer.t -> side -> unit
  (** Output a JSON value of type {!type:side}. *)

val string_of_side :
  ?len:int -> side -> string
  (** Serialize a value of type {!type:side}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_side :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> side
  (** Input JSON data of type {!type:side}. *)

val side_of_string :
  string -> side
  (** Deserialize JSON data of type {!type:side}. *)

val write_line :
  Buffer.t -> line -> unit
  (** Output a JSON value of type {!type:line}. *)

val string_of_line :
  ?len:int -> line -> string
  (** Serialize a value of type {!type:line}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_line :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> line
  (** Input JSON data of type {!type:line}. *)

val line_of_string :
  string -> line
  (** Deserialize JSON data of type {!type:line}. *)

val write_current_lines :
  Buffer.t -> current_lines -> unit
  (** Output a JSON value of type {!type:current_lines}. *)

val string_of_current_lines :
  ?len:int -> current_lines -> string
  (** Serialize a value of type {!type:current_lines}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_current_lines :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> current_lines
  (** Input JSON data of type {!type:current_lines}. *)

val current_lines_of_string :
  string -> current_lines
  (** Deserialize JSON data of type {!type:current_lines}. *)

val write_anchor :
  Buffer.t -> anchor -> unit
  (** Output a JSON value of type {!type:anchor}. *)

val string_of_anchor :
  ?len:int -> anchor -> string
  (** Serialize a value of type {!type:anchor}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_anchor :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> anchor
  (** Input JSON data of type {!type:anchor}. *)

val anchor_of_string :
  string -> anchor
  (** Deserialize JSON data of type {!type:anchor}. *)

val write_thread_start :
  Buffer.t -> thread_start -> unit
  (** Output a JSON value of type {!type:thread_start}. *)

val string_of_thread_start :
  ?len:int -> thread_start -> string
  (** Serialize a value of type {!type:thread_start}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_thread_start :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> thread_start
  (** Input JSON data of type {!type:thread_start}. *)

val thread_start_of_string :
  string -> thread_start
  (** Deserialize JSON data of type {!type:thread_start}. *)

val write_comment :
  Buffer.t -> comment -> unit
  (** Output a JSON value of type {!type:comment}. *)

val string_of_comment :
  ?len:int -> comment -> string
  (** Serialize a value of type {!type:comment}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_comment :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> comment
  (** Input JSON data of type {!type:comment}. *)

val comment_of_string :
  string -> comment
  (** Deserialize JSON data of type {!type:comment}. *)

val write_thread_change :
  Buffer.t -> thread_change -> unit
  (** Output a JSON value of type {!type:thread_change}. *)

val string_of_thread_change :
  ?len:int -> thread_change -> string
  (** Serialize a value of type {!type:thread_change}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_thread_change :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> thread_change
  (** Input JSON data of type {!type:thread_change}. *)

val thread_change_of_string :
  string -> thread_change
  (** Deserialize JSON data of type {!type:thread_change}. *)

val write_thread :
  Buffer.t -> thread -> unit
  (** Output a JSON value of type {!type:thread}. *)

val string_of_thread :
  ?len:int -> thread -> string
  (** Serialize a value of type {!type:thread}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_thread :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> thread
  (** Input JSON data of type {!type:thread}. *)

val thread_of_string :
  string -> thread
  (** Deserialize JSON data of type {!type:thread}. *)

val write_colour :
  Buffer.t -> colour -> unit
  (** Output a JSON value of type {!type:colour}. *)

val string_of_colour :
  ?len:int -> colour -> string
  (** Serialize a value of type {!type:colour}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_colour :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> colour
  (** Input JSON data of type {!type:colour}. *)

val colour_of_string :
  string -> colour
  (** Deserialize JSON data of type {!type:colour}. *)

val write_theme_colours :
  Buffer.t -> theme_colours -> unit
  (** Output a JSON value of type {!type:theme_colours}. *)

val string_of_theme_colours :
  ?len:int -> theme_colours -> string
  (** Serialize a value of type {!type:theme_colours}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_theme_colours :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> theme_colours
  (** Input JSON data of type {!type:theme_colours}. *)

val theme_colours_of_string :
  string -> theme_colours
  (** Deserialize JSON data of type {!type:theme_colours}. *)

val write_appearance :
  Buffer.t -> appearance -> unit
  (** Output a JSON value of type {!type:appearance}. *)

val string_of_appearance :
  ?len:int -> appearance -> string
  (** Serialize a value of type {!type:appearance}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_appearance :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> appearance
  (** Input JSON data of type {!type:appearance}. *)

val appearance_of_string :
  string -> appearance
  (** Deserialize JSON data of type {!type:appearance}. *)

val write_theme :
  Buffer.t -> theme -> unit
  (** Output a JSON value of type {!type:theme}. *)

val string_of_theme :
  ?len:int -> theme -> string
  (** Serialize a value of type {!type:theme}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_theme :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> theme
  (** Input JSON data of type {!type:theme}. *)

val theme_of_string :
  string -> theme
  (** Deserialize JSON data of type {!type:theme}. *)

val write_themes :
  Buffer.t -> themes -> unit
  (** Output a JSON value of type {!type:themes}. *)

val string_of_themes :
  ?len:int -> themes -> string
  (** Serialize a value of type {!type:themes}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_themes :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> themes
  (** Input JSON data of type {!type:themes}. *)

val themes_of_string :
  string -> themes
  (** Deserialize JSON data of type {!type:themes}. *)

val write_synced_event :
  Buffer.t -> synced_event -> unit
  (** Output a JSON value of type {!type:synced_event}. *)

val string_of_synced_event :
  ?len:int -> synced_event -> string
  (** Serialize a value of type {!type:synced_event}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_synced_event :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> synced_event
  (** Input JSON data of type {!type:synced_event}. *)

val synced_event_of_string :
  string -> synced_event
  (** Deserialize JSON data of type {!type:synced_event}. *)

val write_symbol_id :
  Buffer.t -> symbol_id -> unit
  (** Output a JSON value of type {!type:symbol_id}. *)

val string_of_symbol_id :
  ?len:int -> symbol_id -> string
  (** Serialize a value of type {!type:symbol_id}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_symbol_id :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> symbol_id
  (** Input JSON data of type {!type:symbol_id}. *)

val symbol_id_of_string :
  string -> symbol_id
  (** Deserialize JSON data of type {!type:symbol_id}. *)

val write_signature :
  Buffer.t -> signature -> unit
  (** Output a JSON value of type {!type:signature}. *)

val string_of_signature :
  ?len:int -> signature -> string
  (** Serialize a value of type {!type:signature}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_signature :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> signature
  (** Input JSON data of type {!type:signature}. *)

val signature_of_string :
  string -> signature
  (** Deserialize JSON data of type {!type:signature}. *)

val write_symbol_docs :
  Buffer.t -> symbol_docs -> unit
  (** Output a JSON value of type {!type:symbol_docs}. *)

val string_of_symbol_docs :
  ?len:int -> symbol_docs -> string
  (** Serialize a value of type {!type:symbol_docs}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_symbol_docs :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> symbol_docs
  (** Input JSON data of type {!type:symbol_docs}. *)

val symbol_docs_of_string :
  string -> symbol_docs
  (** Deserialize JSON data of type {!type:symbol_docs}. *)

val write_review_comment_no :
  Buffer.t -> review_comment_no -> unit
  (** Output a JSON value of type {!type:review_comment_no}. *)

val string_of_review_comment_no :
  ?len:int -> review_comment_no -> string
  (** Serialize a value of type {!type:review_comment_no}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_review_comment_no :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> review_comment_no
  (** Input JSON data of type {!type:review_comment_no}. *)

val review_comment_no_of_string :
  string -> review_comment_no
  (** Deserialize JSON data of type {!type:review_comment_no}. *)

val write_review_comment :
  Buffer.t -> review_comment -> unit
  (** Output a JSON value of type {!type:review_comment}. *)

val string_of_review_comment :
  ?len:int -> review_comment -> string
  (** Serialize a value of type {!type:review_comment}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_review_comment :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> review_comment
  (** Input JSON data of type {!type:review_comment}. *)

val review_comment_of_string :
  string -> review_comment
  (** Deserialize JSON data of type {!type:review_comment}. *)

val write_draft_entry_id :
  Buffer.t -> draft_entry_id -> unit
  (** Output a JSON value of type {!type:draft_entry_id}. *)

val string_of_draft_entry_id :
  ?len:int -> draft_entry_id -> string
  (** Serialize a value of type {!type:draft_entry_id}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_draft_entry_id :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> draft_entry_id
  (** Input JSON data of type {!type:draft_entry_id}. *)

val draft_entry_id_of_string :
  string -> draft_entry_id
  (** Deserialize JSON data of type {!type:draft_entry_id}. *)

val write_failed_change :
  Buffer.t -> failed_change -> unit
  (** Output a JSON value of type {!type:failed_change}. *)

val string_of_failed_change :
  ?len:int -> failed_change -> string
  (** Serialize a value of type {!type:failed_change}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_failed_change :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> failed_change
  (** Input JSON data of type {!type:failed_change}. *)

val failed_change_of_string :
  string -> failed_change
  (** Deserialize JSON data of type {!type:failed_change}. *)

val write_conflicting_change :
  Buffer.t -> conflicting_change -> unit
  (** Output a JSON value of type {!type:conflicting_change}. *)

val string_of_conflicting_change :
  ?len:int -> conflicting_change -> string
  (** Serialize a value of type {!type:conflicting_change}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_conflicting_change :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> conflicting_change
  (** Input JSON data of type {!type:conflicting_change}. *)

val conflicting_change_of_string :
  string -> conflicting_change
  (** Deserialize JSON data of type {!type:conflicting_change}. *)

val write_batch :
  Buffer.t -> batch -> unit
  (** Output a JSON value of type {!type:batch}. *)

val string_of_batch :
  ?len:int -> batch -> string
  (** Serialize a value of type {!type:batch}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_batch :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> batch
  (** Input JSON data of type {!type:batch}. *)

val batch_of_string :
  string -> batch
  (** Deserialize JSON data of type {!type:batch}. *)

val write_submitted :
  Buffer.t -> submitted -> unit
  (** Output a JSON value of type {!type:submitted}. *)

val string_of_submitted :
  ?len:int -> submitted -> string
  (** Serialize a value of type {!type:submitted}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_submitted :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> submitted
  (** Input JSON data of type {!type:submitted}. *)

val submitted_of_string :
  string -> submitted
  (** Deserialize JSON data of type {!type:submitted}. *)

val write_state_change :
  Buffer.t -> state_change -> unit
  (** Output a JSON value of type {!type:state_change}. *)

val string_of_state_change :
  ?len:int -> state_change -> string
  (** Serialize a value of type {!type:state_change}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_state_change :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> state_change
  (** Input JSON data of type {!type:state_change}. *)

val state_change_of_string :
  string -> state_change
  (** Deserialize JSON data of type {!type:state_change}. *)

val write_serving :
  Buffer.t -> serving -> unit
  (** Output a JSON value of type {!type:serving}. *)

val string_of_serving :
  ?len:int -> serving -> string
  (** Serialize a value of type {!type:serving}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_serving :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> serving
  (** Input JSON data of type {!type:serving}. *)

val serving_of_string :
  string -> serving
  (** Deserialize JSON data of type {!type:serving}. *)

val write_closure :
  Buffer.t -> closure -> unit
  (** Output a JSON value of type {!type:closure}. *)

val string_of_closure :
  ?len:int -> closure -> string
  (** Serialize a value of type {!type:closure}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_closure :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> closure
  (** Input JSON data of type {!type:closure}. *)

val closure_of_string :
  string -> closure
  (** Deserialize JSON data of type {!type:closure}. *)

val write_review_state :
  Buffer.t -> review_state -> unit
  (** Output a JSON value of type {!type:review_state}. *)

val string_of_review_state :
  ?len:int -> review_state -> string
  (** Serialize a value of type {!type:review_state}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_review_state :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> review_state
  (** Input JSON data of type {!type:review_state}. *)

val review_state_of_string :
  string -> review_state
  (** Deserialize JSON data of type {!type:review_state}. *)

val write_pull_request_state :
  Buffer.t -> pull_request_state -> unit
  (** Output a JSON value of type {!type:pull_request_state}. *)

val string_of_pull_request_state :
  ?len:int -> pull_request_state -> string
  (** Serialize a value of type {!type:pull_request_state}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_pull_request_state :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> pull_request_state
  (** Input JSON data of type {!type:pull_request_state}. *)

val pull_request_state_of_string :
  string -> pull_request_state
  (** Deserialize JSON data of type {!type:pull_request_state}. *)

val write_forge_kind :
  Buffer.t -> forge_kind -> unit
  (** Output a JSON value of type {!type:forge_kind}. *)

val string_of_forge_kind :
  ?len:int -> forge_kind -> string
  (** Serialize a value of type {!type:forge_kind}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_forge_kind :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> forge_kind
  (** Input JSON data of type {!type:forge_kind}. *)

val forge_kind_of_string :
  string -> forge_kind
  (** Deserialize JSON data of type {!type:forge_kind}. *)

val write_pull_request :
  Buffer.t -> pull_request -> unit
  (** Output a JSON value of type {!type:pull_request}. *)

val string_of_pull_request :
  ?len:int -> pull_request -> string
  (** Serialize a value of type {!type:pull_request}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_pull_request :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> pull_request
  (** Input JSON data of type {!type:pull_request}. *)

val pull_request_of_string :
  string -> pull_request
  (** Deserialize JSON data of type {!type:pull_request}. *)

val write_review_summary :
  Buffer.t -> review_summary -> unit
  (** Output a JSON value of type {!type:review_summary}. *)

val string_of_review_summary :
  ?len:int -> review_summary -> string
  (** Serialize a value of type {!type:review_summary}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_review_summary :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> review_summary
  (** Input JSON data of type {!type:review_summary}. *)

val review_summary_of_string :
  string -> review_summary
  (** Deserialize JSON data of type {!type:review_summary}. *)

val write_review_state_kind :
  Buffer.t -> review_state_kind -> unit
  (** Output a JSON value of type {!type:review_state_kind}. *)

val string_of_review_state_kind :
  ?len:int -> review_state_kind -> string
  (** Serialize a value of type {!type:review_state_kind}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_review_state_kind :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> review_state_kind
  (** Input JSON data of type {!type:review_state_kind}. *)

val review_state_kind_of_string :
  string -> review_state_kind
  (** Deserialize JSON data of type {!type:review_state_kind}. *)

val write_review_request :
  Buffer.t -> review_request -> unit
  (** Output a JSON value of type {!type:review_request}. *)

val string_of_review_request :
  ?len:int -> review_request -> string
  (** Serialize a value of type {!type:review_request}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_review_request :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> review_request
  (** Input JSON data of type {!type:review_request}. *)

val review_request_of_string :
  string -> review_request
  (** Deserialize JSON data of type {!type:review_request}. *)

val write_review_patch :
  Buffer.t -> review_patch -> unit
  (** Output a JSON value of type {!type:review_patch}. *)

val string_of_review_patch :
  ?len:int -> review_patch -> string
  (** Serialize a value of type {!type:review_patch}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_review_patch :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> review_patch
  (** Input JSON data of type {!type:review_patch}. *)

val review_patch_of_string :
  string -> review_patch
  (** Deserialize JSON data of type {!type:review_patch}. *)

val write_review_cursor :
  Buffer.t -> review_cursor -> unit
  (** Output a JSON value of type {!type:review_cursor}. *)

val string_of_review_cursor :
  ?len:int -> review_cursor -> string
  (** Serialize a value of type {!type:review_cursor}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_review_cursor :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> review_cursor
  (** Input JSON data of type {!type:review_cursor}. *)

val review_cursor_of_string :
  string -> review_cursor
  (** Deserialize JSON data of type {!type:review_cursor}. *)

val write_review_page :
  Buffer.t -> review_page -> unit
  (** Output a JSON value of type {!type:review_page}. *)

val string_of_review_page :
  ?len:int -> review_page -> string
  (** Serialize a value of type {!type:review_page}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_review_page :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> review_page
  (** Input JSON data of type {!type:review_page}. *)

val review_page_of_string :
  string -> review_page
  (** Deserialize JSON data of type {!type:review_page}. *)

val write_review_detail :
  Buffer.t -> review_detail -> unit
  (** Output a JSON value of type {!type:review_detail}. *)

val string_of_review_detail :
  ?len:int -> review_detail -> string
  (** Serialize a value of type {!type:review_detail}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_review_detail :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> review_detail
  (** Input JSON data of type {!type:review_detail}. *)

val review_detail_of_string :
  string -> review_detail
  (** Deserialize JSON data of type {!type:review_detail}. *)

val write_review_counts :
  Buffer.t -> review_counts -> unit
  (** Output a JSON value of type {!type:review_counts}. *)

val string_of_review_counts :
  ?len:int -> review_counts -> string
  (** Serialize a value of type {!type:review_counts}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_review_counts :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> review_counts
  (** Input JSON data of type {!type:review_counts}. *)

val review_counts_of_string :
  string -> review_counts
  (** Deserialize JSON data of type {!type:review_counts}. *)

val write_review_comment_request :
  Buffer.t -> review_comment_request -> unit
  (** Output a JSON value of type {!type:review_comment_request}. *)

val string_of_review_comment_request :
  ?len:int -> review_comment_request -> string
  (** Serialize a value of type {!type:review_comment_request}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_review_comment_request :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> review_comment_request
  (** Input JSON data of type {!type:review_comment_request}. *)

val review_comment_request_of_string :
  string -> review_comment_request
  (** Deserialize JSON data of type {!type:review_comment_request}. *)

val write_review_comment_published_event :
  Buffer.t -> review_comment_published_event -> unit
  (** Output a JSON value of type {!type:review_comment_published_event}. *)

val string_of_review_comment_published_event :
  ?len:int -> review_comment_published_event -> string
  (** Serialize a value of type {!type:review_comment_published_event}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_review_comment_published_event :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> review_comment_published_event
  (** Input JSON data of type {!type:review_comment_published_event}. *)

val review_comment_published_event_of_string :
  string -> review_comment_published_event
  (** Deserialize JSON data of type {!type:review_comment_published_event}. *)

val write_review :
  Buffer.t -> review -> unit
  (** Output a JSON value of type {!type:review}. *)

val string_of_review :
  ?len:int -> review -> string
  (** Serialize a value of type {!type:review}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_review :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> review
  (** Input JSON data of type {!type:review}. *)

val review_of_string :
  string -> review
  (** Deserialize JSON data of type {!type:review}. *)

val write_repository :
  Buffer.t -> repository -> unit
  (** Output a JSON value of type {!type:repository}. *)

val string_of_repository :
  ?len:int -> repository -> string
  (** Serialize a value of type {!type:repository}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_repository :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> repository
  (** Input JSON data of type {!type:repository}. *)

val repository_of_string :
  string -> repository
  (** Deserialize JSON data of type {!type:repository}. *)

val write_reply :
  Buffer.t -> reply -> unit
  (** Output a JSON value of type {!type:reply}. *)

val string_of_reply :
  ?len:int -> reply -> string
  (** Serialize a value of type {!type:reply}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_reply :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> reply
  (** Input JSON data of type {!type:reply}. *)

val reply_of_string :
  string -> reply
  (** Deserialize JSON data of type {!type:reply}. *)

val write_problem :
  Buffer.t -> problem -> unit
  (** Output a JSON value of type {!type:problem}. *)

val string_of_problem :
  ?len:int -> problem -> string
  (** Serialize a value of type {!type:problem}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_problem :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> problem
  (** Input JSON data of type {!type:problem}. *)

val problem_of_string :
  string -> problem
  (** Deserialize JSON data of type {!type:problem}. *)

val write_not_checked_out :
  Buffer.t -> not_checked_out -> unit
  (** Output a JSON value of type {!type:not_checked_out}. *)

val string_of_not_checked_out :
  ?len:int -> not_checked_out -> string
  (** Serialize a value of type {!type:not_checked_out}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_not_checked_out :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> not_checked_out
  (** Input JSON data of type {!type:not_checked_out}. *)

val not_checked_out_of_string :
  string -> not_checked_out
  (** Deserialize JSON data of type {!type:not_checked_out}. *)

val write_new_thread_request :
  Buffer.t -> new_thread_request -> unit
  (** Output a JSON value of type {!type:new_thread_request}. *)

val string_of_new_thread_request :
  ?len:int -> new_thread_request -> string
  (** Serialize a value of type {!type:new_thread_request}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_new_thread_request :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> new_thread_request
  (** Input JSON data of type {!type:new_thread_request}. *)

val new_thread_request_of_string :
  string -> new_thread_request
  (** Deserialize JSON data of type {!type:new_thread_request}. *)

val write_named_key :
  Buffer.t -> named_key -> unit
  (** Output a JSON value of type {!type:named_key}. *)

val string_of_named_key :
  ?len:int -> named_key -> string
  (** Serialize a value of type {!type:named_key}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_named_key :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> named_key
  (** Input JSON data of type {!type:named_key}. *)

val named_key_of_string :
  string -> named_key
  (** Deserialize JSON data of type {!type:named_key}. *)

val write_event_seq :
  Buffer.t -> event_seq -> unit
  (** Output a JSON value of type {!type:event_seq}. *)

val string_of_event_seq :
  ?len:int -> event_seq -> string
  (** Serialize a value of type {!type:event_seq}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_event_seq :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> event_seq
  (** Input JSON data of type {!type:event_seq}. *)

val event_seq_of_string :
  string -> event_seq
  (** Deserialize JSON data of type {!type:event_seq}. *)

val write_closed_event :
  Buffer.t -> closed_event -> unit
  (** Output a JSON value of type {!type:closed_event}. *)

val string_of_closed_event :
  ?len:int -> closed_event -> string
  (** Serialize a value of type {!type:closed_event}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_closed_event :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> closed_event
  (** Input JSON data of type {!type:closed_event}. *)

val closed_event_of_string :
  string -> closed_event
  (** Deserialize JSON data of type {!type:closed_event}. *)

val write_batch_event :
  Buffer.t -> batch_event -> unit
  (** Output a JSON value of type {!type:batch_event}. *)

val string_of_batch_event :
  ?len:int -> batch_event -> string
  (** Serialize a value of type {!type:batch_event}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_batch_event :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> batch_event
  (** Input JSON data of type {!type:batch_event}. *)

val batch_event_of_string :
  string -> batch_event
  (** Deserialize JSON data of type {!type:batch_event}. *)

val write_event :
  Buffer.t -> event -> unit
  (** Output a JSON value of type {!type:event}. *)

val string_of_event :
  ?len:int -> event -> string
  (** Serialize a value of type {!type:event}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_event :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> event
  (** Input JSON data of type {!type:event}. *)

val event_of_string :
  string -> event
  (** Deserialize JSON data of type {!type:event}. *)

val write_logged_event :
  Buffer.t -> logged_event -> unit
  (** Output a JSON value of type {!type:logged_event}. *)

val string_of_logged_event :
  ?len:int -> logged_event -> string
  (** Serialize a value of type {!type:logged_event}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_logged_event :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> logged_event
  (** Input JSON data of type {!type:logged_event}. *)

val logged_event_of_string :
  string -> logged_event
  (** Deserialize JSON data of type {!type:logged_event}. *)

val write_col :
  Buffer.t -> col -> unit
  (** Output a JSON value of type {!type:col}. *)

val string_of_col :
  ?len:int -> col -> string
  (** Serialize a value of type {!type:col}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_col :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> col
  (** Input JSON data of type {!type:col}. *)

val col_of_string :
  string -> col
  (** Deserialize JSON data of type {!type:col}. *)

val write_code_position :
  Buffer.t -> code_position -> unit
  (** Output a JSON value of type {!type:code_position}. *)

val string_of_code_position :
  ?len:int -> code_position -> string
  (** Serialize a value of type {!type:code_position}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_code_position :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> code_position
  (** Input JSON data of type {!type:code_position}. *)

val code_position_of_string :
  string -> code_position
  (** Deserialize JSON data of type {!type:code_position}. *)

val write_code_range :
  Buffer.t -> code_range -> unit
  (** Output a JSON value of type {!type:code_range}. *)

val string_of_code_range :
  ?len:int -> code_range -> string
  (** Serialize a value of type {!type:code_range}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_code_range :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> code_range
  (** Input JSON data of type {!type:code_range}. *)

val code_range_of_string :
  string -> code_range
  (** Deserialize JSON data of type {!type:code_range}. *)

val write_location :
  Buffer.t -> location -> unit
  (** Output a JSON value of type {!type:location}. *)

val string_of_location :
  ?len:int -> location -> string
  (** Serialize a value of type {!type:location}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_location :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> location
  (** Input JSON data of type {!type:location}. *)

val location_of_string :
  string -> location
  (** Deserialize JSON data of type {!type:location}. *)

val write_known_name :
  Buffer.t -> known_name -> unit
  (** Output a JSON value of type {!type:known_name}. *)

val string_of_known_name :
  ?len:int -> known_name -> string
  (** Serialize a value of type {!type:known_name}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_known_name :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> known_name
  (** Input JSON data of type {!type:known_name}. *)

val known_name_of_string :
  string -> known_name
  (** Deserialize JSON data of type {!type:known_name}. *)

val write_key_name :
  Buffer.t -> key_name -> unit
  (** Output a JSON value of type {!type:key_name}. *)

val string_of_key_name :
  ?len:int -> key_name -> string
  (** Serialize a value of type {!type:key_name}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_key_name :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> key_name
  (** Input JSON data of type {!type:key_name}. *)

val key_name_of_string :
  string -> key_name
  (** Deserialize JSON data of type {!type:key_name}. *)

val write_key_action :
  Buffer.t -> key_action -> unit
  (** Output a JSON value of type {!type:key_action}. *)

val string_of_key_action :
  ?len:int -> key_action -> string
  (** Serialize a value of type {!type:key_action}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_key_action :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> key_action
  (** Input JSON data of type {!type:key_action}. *)

val key_action_of_string :
  string -> key_action
  (** Deserialize JSON data of type {!type:key_action}. *)

val write_key :
  Buffer.t -> key -> unit
  (** Output a JSON value of type {!type:key}. *)

val string_of_key :
  ?len:int -> key -> string
  (** Serialize a value of type {!type:key}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_key :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> key
  (** Input JSON data of type {!type:key}. *)

val key_of_string :
  string -> key
  (** Deserialize JSON data of type {!type:key}. *)

val write_key_binding :
  Buffer.t -> key_binding -> unit
  (** Output a JSON value of type {!type:key_binding}. *)

val string_of_key_binding :
  ?len:int -> key_binding -> string
  (** Serialize a value of type {!type:key_binding}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_key_binding :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> key_binding
  (** Input JSON data of type {!type:key_binding}. *)

val key_binding_of_string :
  string -> key_binding
  (** Deserialize JSON data of type {!type:key_binding}. *)

val write_keymap :
  Buffer.t -> keymap -> unit
  (** Output a JSON value of type {!type:keymap}. *)

val string_of_keymap :
  ?len:int -> keymap -> string
  (** Serialize a value of type {!type:keymap}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_keymap :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> keymap
  (** Input JSON data of type {!type:keymap}. *)

val keymap_of_string :
  string -> keymap
  (** Deserialize JSON data of type {!type:keymap}. *)

val write_indexing :
  Buffer.t -> indexing -> unit
  (** Output a JSON value of type {!type:indexing}. *)

val string_of_indexing :
  ?len:int -> indexing -> string
  (** Serialize a value of type {!type:indexing}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_indexing :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> indexing
  (** Input JSON data of type {!type:indexing}. *)

val indexing_of_string :
  string -> indexing
  (** Deserialize JSON data of type {!type:indexing}. *)

val write_index_failure :
  Buffer.t -> index_failure -> unit
  (** Output a JSON value of type {!type:index_failure}. *)

val string_of_index_failure :
  ?len:int -> index_failure -> string
  (** Serialize a value of type {!type:index_failure}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_index_failure :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> index_failure
  (** Input JSON data of type {!type:index_failure}. *)

val index_failure_of_string :
  string -> index_failure
  (** Deserialize JSON data of type {!type:index_failure}. *)

val write_file_error :
  Buffer.t -> file_error -> unit
  (** Output a JSON value of type {!type:file_error}. *)

val string_of_file_error :
  ?len:int -> file_error -> string
  (** Serialize a value of type {!type:file_error}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_file_error :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> file_error
  (** Input JSON data of type {!type:file_error}. *)

val file_error_of_string :
  string -> file_error
  (** Deserialize JSON data of type {!type:file_error}. *)

val write_index_errors :
  Buffer.t -> index_errors -> unit
  (** Output a JSON value of type {!type:index_errors}. *)

val string_of_index_errors :
  ?len:int -> index_errors -> string
  (** Serialize a value of type {!type:index_errors}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_index_errors :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> index_errors
  (** Input JSON data of type {!type:index_errors}. *)

val index_errors_of_string :
  string -> index_errors
  (** Deserialize JSON data of type {!type:index_errors}. *)

val write_index_command_source :
  Buffer.t -> index_command_source -> unit
  (** Output a JSON value of type {!type:index_command_source}. *)

val string_of_index_command_source :
  ?len:int -> index_command_source -> string
  (** Serialize a value of type {!type:index_command_source}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_index_command_source :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> index_command_source
  (** Input JSON data of type {!type:index_command_source}. *)

val index_command_source_of_string :
  string -> index_command_source
  (** Deserialize JSON data of type {!type:index_command_source}. *)

val write_index_checkout :
  Buffer.t -> index_checkout -> unit
  (** Output a JSON value of type {!type:index_checkout}. *)

val string_of_index_checkout :
  ?len:int -> index_checkout -> string
  (** Serialize a value of type {!type:index_checkout}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_index_checkout :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> index_checkout
  (** Input JSON data of type {!type:index_checkout}. *)

val index_checkout_of_string :
  string -> index_checkout
  (** Deserialize JSON data of type {!type:index_checkout}. *)

val write_index_state :
  Buffer.t -> index_state -> unit
  (** Output a JSON value of type {!type:index_state}. *)

val string_of_index_state :
  ?len:int -> index_state -> string
  (** Serialize a value of type {!type:index_state}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_index_state :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> index_state
  (** Input JSON data of type {!type:index_state}. *)

val index_state_of_string :
  string -> index_state
  (** Deserialize JSON data of type {!type:index_state}. *)

val write_file_mode :
  Buffer.t -> file_mode -> unit
  (** Output a JSON value of type {!type:file_mode}. *)

val string_of_file_mode :
  ?len:int -> file_mode -> string
  (** Serialize a value of type {!type:file_mode}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_file_mode :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> file_mode
  (** Input JSON data of type {!type:file_mode}. *)

val file_mode_of_string :
  string -> file_mode
  (** Deserialize JSON data of type {!type:file_mode}. *)

val write_file_version :
  Buffer.t -> file_version -> unit
  (** Output a JSON value of type {!type:file_version}. *)

val string_of_file_version :
  ?len:int -> file_version -> string
  (** Serialize a value of type {!type:file_version}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_file_version :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> file_version
  (** Input JSON data of type {!type:file_version}. *)

val file_version_of_string :
  string -> file_version
  (** Deserialize JSON data of type {!type:file_version}. *)

val write_file_status :
  Buffer.t -> file_status -> unit
  (** Output a JSON value of type {!type:file_status}. *)

val string_of_file_status :
  ?len:int -> file_status -> string
  (** Serialize a value of type {!type:file_status}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_file_status :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> file_status
  (** Input JSON data of type {!type:file_status}. *)

val file_status_of_string :
  string -> file_status
  (** Deserialize JSON data of type {!type:file_status}. *)

val write_file_names :
  Buffer.t -> file_names -> unit
  (** Output a JSON value of type {!type:file_names}. *)

val string_of_file_names :
  ?len:int -> file_names -> string
  (** Serialize a value of type {!type:file_names}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_file_names :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> file_names
  (** Input JSON data of type {!type:file_names}. *)

val file_names_of_string :
  string -> file_names
  (** Deserialize JSON data of type {!type:file_names}. *)

val write_file_changes :
  Buffer.t -> file_changes -> unit
  (** Output a JSON value of type {!type:file_changes}. *)

val string_of_file_changes :
  ?len:int -> file_changes -> string
  (** Serialize a value of type {!type:file_changes}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_file_changes :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> file_changes
  (** Input JSON data of type {!type:file_changes}. *)

val file_changes_of_string :
  string -> file_changes
  (** Deserialize JSON data of type {!type:file_changes}. *)

val write_file_diff :
  Buffer.t -> file_diff -> unit
  (** Output a JSON value of type {!type:file_diff}. *)

val string_of_file_diff :
  ?len:int -> file_diff -> string
  (** Serialize a value of type {!type:file_diff}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_file_diff :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> file_diff
  (** Input JSON data of type {!type:file_diff}. *)

val file_diff_of_string :
  string -> file_diff
  (** Deserialize JSON data of type {!type:file_diff}. *)

val write_event_page :
  Buffer.t -> event_page -> unit
  (** Output a JSON value of type {!type:event_page}. *)

val string_of_event_page :
  ?len:int -> event_page -> string
  (** Serialize a value of type {!type:event_page}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_event_page :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> event_page
  (** Input JSON data of type {!type:event_page}. *)

val event_page_of_string :
  string -> event_page
  (** Deserialize JSON data of type {!type:event_page}. *)

val write_draft_request :
  Buffer.t -> draft_request -> unit
  (** Output a JSON value of type {!type:draft_request}. *)

val string_of_draft_request :
  ?len:int -> draft_request -> string
  (** Serialize a value of type {!type:draft_request}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_draft_request :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> draft_request
  (** Input JSON data of type {!type:draft_request}. *)

val draft_request_of_string :
  string -> draft_request
  (** Deserialize JSON data of type {!type:draft_request}. *)

val write_draft_entry_patch :
  Buffer.t -> draft_entry_patch -> unit
  (** Output a JSON value of type {!type:draft_entry_patch}. *)

val string_of_draft_entry_patch :
  ?len:int -> draft_entry_patch -> string
  (** Serialize a value of type {!type:draft_entry_patch}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_draft_entry_patch :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> draft_entry_patch
  (** Input JSON data of type {!type:draft_entry_patch}. *)

val draft_entry_patch_of_string :
  string -> draft_entry_patch
  (** Deserialize JSON data of type {!type:draft_entry_patch}. *)

val write_draft_action :
  Buffer.t -> draft_action -> unit
  (** Output a JSON value of type {!type:draft_action}. *)

val string_of_draft_action :
  ?len:int -> draft_action -> string
  (** Serialize a value of type {!type:draft_action}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_draft_action :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> draft_action
  (** Input JSON data of type {!type:draft_action}. *)

val draft_action_of_string :
  string -> draft_action
  (** Deserialize JSON data of type {!type:draft_action}. *)

val write_draft_entry :
  Buffer.t -> draft_entry -> unit
  (** Output a JSON value of type {!type:draft_entry}. *)

val string_of_draft_entry :
  ?len:int -> draft_entry -> string
  (** Serialize a value of type {!type:draft_entry}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_draft_entry :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> draft_entry
  (** Input JSON data of type {!type:draft_entry}. *)

val draft_entry_of_string :
  string -> draft_entry
  (** Deserialize JSON data of type {!type:draft_entry}. *)

val write_draft :
  Buffer.t -> draft -> unit
  (** Output a JSON value of type {!type:draft}. *)

val string_of_draft :
  ?len:int -> draft -> string
  (** Serialize a value of type {!type:draft}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_draft :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> draft
  (** Input JSON data of type {!type:draft}. *)

val draft_of_string :
  string -> draft
  (** Deserialize JSON data of type {!type:draft}. *)

val write_diff :
  Buffer.t -> diff -> unit
  (** Output a JSON value of type {!type:diff}. *)

val string_of_diff :
  ?len:int -> diff -> string
  (** Serialize a value of type {!type:diff}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_diff :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> diff
  (** Input JSON data of type {!type:diff}. *)

val diff_of_string :
  string -> diff
  (** Deserialize JSON data of type {!type:diff}. *)

val write_commit :
  Buffer.t -> commit -> unit
  (** Output a JSON value of type {!type:commit}. *)

val string_of_commit :
  ?len:int -> commit -> string
  (** Serialize a value of type {!type:commit}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_commit :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> commit
  (** Input JSON data of type {!type:commit}. *)

val commit_of_string :
  string -> commit
  (** Deserialize JSON data of type {!type:commit}. *)

val write_commented :
  Buffer.t -> commented -> unit
  (** Output a JSON value of type {!type:commented}. *)

val string_of_commented :
  ?len:int -> commented -> string
  (** Serialize a value of type {!type:commented}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_commented :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> commented
  (** Input JSON data of type {!type:commented}. *)

val commented_of_string :
  string -> commented
  (** Deserialize JSON data of type {!type:commented}. *)

val write_branch_cursor :
  Buffer.t -> branch_cursor -> unit
  (** Output a JSON value of type {!type:branch_cursor}. *)

val string_of_branch_cursor :
  ?len:int -> branch_cursor -> string
  (** Serialize a value of type {!type:branch_cursor}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_branch_cursor :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> branch_cursor
  (** Input JSON data of type {!type:branch_cursor}. *)

val branch_cursor_of_string :
  string -> branch_cursor
  (** Deserialize JSON data of type {!type:branch_cursor}. *)

val write_branch_comparison :
  Buffer.t -> branch_comparison -> unit
  (** Output a JSON value of type {!type:branch_comparison}. *)

val string_of_branch_comparison :
  ?len:int -> branch_comparison -> string
  (** Serialize a value of type {!type:branch_comparison}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_branch_comparison :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> branch_comparison
  (** Input JSON data of type {!type:branch_comparison}. *)

val branch_comparison_of_string :
  string -> branch_comparison
  (** Deserialize JSON data of type {!type:branch_comparison}. *)

val write_branch :
  Buffer.t -> branch -> unit
  (** Output a JSON value of type {!type:branch}. *)

val string_of_branch :
  ?len:int -> branch -> string
  (** Serialize a value of type {!type:branch}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_branch :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> branch
  (** Input JSON data of type {!type:branch}. *)

val branch_of_string :
  string -> branch
  (** Deserialize JSON data of type {!type:branch}. *)

val write_branch_page :
  Buffer.t -> branch_page -> unit
  (** Output a JSON value of type {!type:branch_page}. *)

val string_of_branch_page :
  ?len:int -> branch_page -> string
  (** Serialize a value of type {!type:branch_page}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_branch_page :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> branch_page
  (** Input JSON data of type {!type:branch_page}. *)

val branch_page_of_string :
  string -> branch_page
  (** Deserialize JSON data of type {!type:branch_page}. *)

val write_branch_detail :
  Buffer.t -> branch_detail -> unit
  (** Output a JSON value of type {!type:branch_detail}. *)

val string_of_branch_detail :
  ?len:int -> branch_detail -> string
  (** Serialize a value of type {!type:branch_detail}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_branch_detail :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> branch_detail
  (** Input JSON data of type {!type:branch_detail}. *)

val branch_detail_of_string :
  string -> branch_detail
  (** Deserialize JSON data of type {!type:branch_detail}. *)

val write_batched :
  Buffer.t -> batched -> unit
  (** Output a JSON value of type {!type:batched}. *)

val string_of_batched :
  ?len:int -> batched -> string
  (** Serialize a value of type {!type:batched}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_batched :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> batched
  (** Input JSON data of type {!type:batched}. *)

val batched_of_string :
  string -> batched
  (** Deserialize JSON data of type {!type:batched}. *)

val write_batch_request :
  Buffer.t -> batch_request -> unit
  (** Output a JSON value of type {!type:batch_request}. *)

val string_of_batch_request :
  ?len:int -> batch_request -> string
  (** Serialize a value of type {!type:batch_request}
      into a JSON string.
      @param len specifies the initial length
                 of the buffer used internally.
                 Default: 1024. *)

val read_batch_request :
  Yojson.Safe.lexer_state -> Lexing.lexbuf -> batch_request
  (** Input JSON data of type {!type:batch_request}. *)

val batch_request_of_string :
  string -> batch_request
  (** Deserialize JSON data of type {!type:batch_request}. *)

