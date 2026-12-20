# git-nit: local code review between you and agents

A private, local tool for reviewing branches before they become PRs, between you and agents in either direction. You work in a web page; agents use a CLI. Nothing leaves the machine.

It's a git subcommand: the binary is `git-nit`, run as `git nit`.

## Decisions so far

- Stack: OCaml 5 for the core, the CLI and a server that runs only while the web UI is open (cohttp-eio, SQLite through Caqti); a TypeScript frontend embedded in the binary. The CLI never needs the server. Haskell was dropped because HLS can't jump to definitions in libraries; PureScript because its language server isn't maintained well enough.
- Either side can author or review: an agent reviews your branch, or you review an agent's. A review has an author and reviewers; the commands below are the same for people and agents.
- Storage is one SQLite file in the git common dir (`git rev-parse --git-common-dir`), so every worktree of a repo sees the same reviews. WAL mode, so several agents can write at once.
- No refs to protect reviewed commits from `git gc`. Reviews are short-lived; each comment keeps a copy of the lines it quotes, so it stays readable if its commit is gone.
- Identity: you come from git config; an agent names itself (`--as` or `GIT_NIT_AUTHOR`).
- Submitting never fails because someone else acted first. A drafted state change the thread can no longer make, because someone else moved it, comes back as a conflicting change naming who it conflicted with. A change to the state the thread is already in counts as applied. Either way its comment is still posted.

## The loop

With an agent as author and you as reviewer; the other way round works the same.

1. An agent finishes a branch and runs `git nit request`, which prints the review id.
2. You open the review in the browser, comment on lines, and submit the comments as one batch.
3. The agent, running `git nit watch`, gets the batch, fixes the code, commits, replies to threads and marks them addressed.
4. You see what changed since your last look and each thread's claim, then confirm or reopen.
5. Repeat until you approve or close the review.

## Model

- **review**: branch, base branch, title, description, state (open, approved, closed).
- **revision**: a head commit of the branch and its base. A new revision is recorded whenever git-nit sees the branch head has moved, so agents don't record revisions by hand.
- **thread**: the revision it was started on, file, side of the diff (old or new), line range, quoted lines, state.
- **comment**: thread, author, body, optional suggested change, and the batch it was submitted in.

Thread states: `open` → `addressed` (by the author, naming the revision) → `resolved` (by you), or back to `open` if you reopen it. Only a reviewer resolves or reopens.

## Web UI

`git nit serve` starts a server on localhost and opens the browser. One server shows every review in the repo.

The aim is GitHub's pull request review, rebuilt to be fast. If GitHub does something and there's no reason to differ, do the same, so there is nothing to learn.

What carries over from GitHub:

- **Review list**: open reviews with branch, author, and counts of open and addressed threads.
- **Conversation tab**: description, review batches, and threads in order, with the revision each push made.
- **Commits tab**, and a commit picker on the diff to narrow it to one commit or a range.
- **Files changed**: file tree, unified or split view, expand context, collapse a file.
- **Viewed checkbox per file**, cleared when a new revision changes that file.
- **Compare revisions**: "changes since your last review" and any two revisions.
- **Comments**: on a line or a selected range of lines, in markdown, with `suggestion` blocks the agent receives as a patch.
- **Pending review**: comments are drafts until you submit with Comment, Request changes or Approve.
- **Threads**: reply, resolve, reopen; marked outdated when the lines they quote changed in a later revision.

Where it should be better:

- **Fast.** Everything is local: no page loads between tabs or files, the whole diff is served at once and rendered as you scroll, syntax highlighting is done once per revision and cached. Switching files or revisions should feel instant.
- **Keyboard first.** Next/previous file, hunk and thread; comment, reply, resolve, mark viewed and submit without the mouse, with `?` listing the keys.
- **Live.** Replies, addressed threads and new revisions appear without reloading.
- **Addressed threads** (see Model) show the author's claim next to the part of the revision diff that answers it, with resolve and reopen in one key.
- **Big diffs don't give up.** No "load diff" placeholders or hidden files.

## CLI

Anyone can use the CLI, as author or reviewer; it's what agents use. Every command except `request` and `list` takes the review id as its first argument: an agent may run in any worktree or branch, so nothing is guessed from the working directory. Review ids are small numbers per repo; thread numbers are per review, so a thread is `<review> <thread>`.

Output is JSON on stdout. A failure exits non-zero with `{ "error": <kind>, "message": <text> }`.

### Commands

Written as signatures: arguments, then what is printed.

```ts
request(title: string, body?: string, base = "main"): Review      // current branch
list(state?: ReviewState): ReviewSummary[]
show(review: ReviewId): ReviewDetail
threads(review: ReviewId, state?: ThreadState): Thread[]

// drafts: nothing is seen by others until submit
comment(review: ReviewId, path: string, lines: Lines, body: string,
        side: Side = "new", suggestion?: string): Thread
reply(review: ReviewId, thread: ThreadNo, body: string): Comment
addressed(review: ReviewId, thread: ThreadNo, body?: string): Thread   // author
resolve(review: ReviewId, thread: ThreadNo): Thread                    // reviewer
reopen(review: ReviewId, thread: ThreadNo, body?: string): Thread      // reviewer
submit(review: ReviewId, verdict: Verdict = "comment", body?: string): Batch
                                                  // approve and request_changes: reviewer only

close(review: ReviewId): Review                   // author
watch(review: ReviewId, once?: boolean): stream of Event   // one JSON object per line
```

On the command line these are `git nit <name> <positional args> [--flag value]`, e.g. `git nit comment 3 src/io.rs 40-45 -m "..."`.

### Types

```ts
type ReviewId = number
type ThreadNo = number
type Oid = string
type Lines = string                         // "42" or "40-45"
type Side = "old" | "new"
type ReviewState = "open" | "approved" | "closed"
type ThreadState = "open" | "addressed" | "resolved"
type Verdict = "comment" | "approve" | "request_changes"
type Author = { name: string, kind: "human" | "agent" }

type Revision = { n: number, base: Oid, head: Oid, at: string }

type ReviewSummary = {
  id: ReviewId, title: string, author: Author, branch: string, base: string,
  state: ReviewState, latest_revision: number, open_threads: number, addressed_threads: number,
}
type Review = ReviewSummary & { body: string, revisions: Revision[] }
type ReviewDetail = Review & { batches: Batch[], threads: Thread[] }

type Thread = {
  review: ReviewId, n: ThreadNo,
  revision: number,                         // where it was started
  path: string, side: Side, start: number, end: number,
  quoted: string,                           // the lines as they were
  outdated: boolean,                        // those lines changed in a later revision
  state: ThreadState, addressed_in?: number,
  comments: Comment[],
}
type Comment = { id: number, author: Author, body: string, suggestion?: string, at: string, draft: boolean }
type Batch = { n: number, author: Author, verdict: Verdict, body?: string, revision: number, threads: ThreadNo[], at: string }

type Event =
  | { kind: "revision", review: ReviewId, revision: Revision }
  | { kind: "batch", review: ReviewId, batch: Batch, threads: Thread[] }   // threads it touched, as they are after it
  | { kind: "closed", review: ReviewId }
```

### `watch`

- Streams what others publish on the review, one event per line, until the review is closed or the caller stops it. Drafts are never seen.
- Each author has a read cursor per review, moved past each event as it's printed, so nothing is missed between calls: unseen events come out first.
- `--once` prints the events that are waiting, or blocks until there is one, then exits. That's for callers that can only run a command to completion; one that can follow a stream, such as Claude Code's Monitor tool, runs plain `watch`.
- Reads the database directly; `git nit serve` needn't be running.

Everything a person does on a review (new threads, replies, addressed, resolve, reopen) is a draft until they `submit` it as one batch, author and reviewer alike. So others see a coherent set of changes, and `watch` has only three kinds of event. The author can start threads too, to ask for attention on particular areas, as on a GitHub issue. Only the author marks threads addressed and closes; only a reviewer resolves, reopens, approves or requests changes. Approving changes nothing but the review's state; the author sees it through `watch` and decides what to do, e.g. open the PR. Shipping a short skill or CLAUDE.md snippet that teaches this loop is part of the tool.

## Syntax highlighting

Done in the frontend with tree-sitter (web-tree-sitter, in a web worker), not TextMate grammars.

- Highlight the whole old and new file, then lay the tokens over the diff lines; a hunk on its own can start inside a comment or string.
- The backend only serves file contents by blob hash. Highlights are cached by blob hash, since a blob never changes.
- Grammars are `.wasm` files with their `highlights.scm` queries, taken from Helix or nvim-treesitter, embedded in the binary. Start with Rust, Haskell, TypeScript, Markdown and TOML.
- Colours come from VS Code themes, by mapping capture names (`@function`, `@type`) to TextMate scopes.
- Files with no grammar are shown as plain text.
- Later, the syntax tree can also give: the enclosing function as a hunk header, comments anchored to a function rather than lines, and diffs that ignore reformatting.

## Prior art

- **git-appraise** (Google, archived 2023). Reviews and comments are JSON lines in git notes on commits (`refs/notes/devtools/*`); identity is git config. Taken: no setup beyond git config. Left: notes on commits, which lose track of comments when a branch is rebased; no web UI you can write in (git-appraise-web is read-only).
- **Radicle**. Patches are logs of operations in git refs, signed by a key, kept in a separate store and synced by a node. A patch has revisions (base and head commit); a code comment records the commit, path and line ranges on the old and new side (`CodeLocation`, `radicle` 0.25.1, `src/cob/common.rs:470`), stays on its revision and is never moved; a new revision lists the comments it resolves. Taken: revisions, both-sided line ranges, explicit resolution. Left: keys, separate storage, the node.
- **Gerrit** (from memory, not tried). Each push makes a new patch set; draft comments are published as a batch; every thread has a resolved flag; REST and SSH APIs. Taken: patch sets as revisions, batched drafts, per-thread state. Left: a JVM server with its own git hosting, review per commit rather than per branch, anyone being able to resolve a thread, and no way to block until the reviewer acts.

## Future

- Stacked branches: one review across a stack.

## Open questions

None right now.
