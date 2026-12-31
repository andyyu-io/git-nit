# git-nit: local code review between you and agents

A private, local tool for reviewing branches before they become PRs, between you and agents in either direction. You work in a web page; agents use a CLI. Nothing leaves the machine but what you publish on a pull request.

It's a git subcommand: the binary is `git-nit`, run as `git nit`.

## Decisions so far

- Stack: OCaml 5 for the core, the CLI and a server that runs only while the web UI is open (cohttp-eio, SQLite through Caqti); a TypeScript frontend embedded in the binary. The CLI never needs the server. Haskell was dropped because HLS can't jump to definitions in libraries; PureScript because its language server isn't maintained well enough.
- Frontend: Solid with TypeScript, built by Vite. Big diffs render only the lines on screen (TanStack Virtual). The TypeScript types and JSON readers are generated from `lib/model/api.atd` by atdts, like the OCaml ones, and the built files are embedded in the binary and served from `/`.
- Either side can author or review: an agent reviews your branch, or you review an agent's. A review has an author and reviewers; the commands below are the same for people and agents.
- Paths are one type, `Path`, absolute or relative, after Rust's `std::path`: the user's call, over a type for each. It is normalised when made (no `.` or empty components), so `./a.txt` names the same file as `a.txt`. All filesystem operations go through `Fs`, on Eio.
- Storage is one SQLite file in the git common dir (`git rev-parse --git-common-dir`), so every worktree of a repo sees the same reviews. WAL mode, so several agents can write at once.
- No refs to protect reviewed commits from `git gc`. Reviews are short-lived; each comment keeps a copy of the lines it quotes, so it stays readable if its commit is gone. A thread whose patchset's commit is gone counts as outdated.
- Identity: a name is enough. An agent names itself (`--as` or `GIT_NIT_AUTHOR`); otherwise it's `user.name` from git config. Acting as an agent without a name fails with `agent_needs_name` rather than taking `user.name`, which is the person's: an agent that took it would act as the person, or fail with `author_kind_mismatch` (#18).
- Whether an author is a person or an agent is a stored fact, never guessed from the name: an agent says so with `--agent`, or `GIT_NIT_AGENT=1` set once in its environment, and the page marks it as GitHub marks a bot. The kind belongs to the name, not to each action: the `authors` table records the kind a name first acts as, and a name that later acts as the other kind fails with `author_kind_mismatch`, so one name never shows both ways. Anything the actor asks to change checks; reads don't, even when a read records a new patchset or moves the event cursor. Names from before kinds existed are people. The JSON gives every author as `{name, kind}`.
- Submitting never fails because someone else acted first. A drafted state change the thread can no longer make, because someone else moved it, comes back as a conflicting change naming who it conflicted with. A change to the state the thread is already in changes nothing and counts as applied, and drafting one is accepted like any other change, so the two agree (the user's call); a transition the rules don't allow still fails to draft with `invalid_thread_transition`. Either way its comment is still posted. A thread's `valid_transitions` still leaves out its current state, since there's no reason to offer it.

## The loop

With an agent as author and you as reviewer; the other way round works the same.

1. An agent finishes a branch and runs `git nit review request`, which prints the review id.
2. You open the review in the browser, comment on lines, and submit the comments as one batch.
3. The agent, running `git nit review watch`, gets the batch, fixes the code, commits, replies to threads and marks them addressed.
4. You see what changed since your last look and each thread's claim, then confirm or reopen.
5. Repeat until you approve or close the review.

## Model

- **review**: branch, base branch, title, description, state (open, approved, closed). The closed state carries who closed it and when, so there is no separate field that could disagree with it (the user's call): in JSON a review's `state` is `"open"`, `"approved"` or `{"closed": {"by": ..., "at": ...}}`. The database keeps the state column and `closed_by`/`closed_at` beside it, and a row where they disagree fails to read as a broken invariant. Where only which state is meant (`?state=` on a list, `valid_transitions`, the patch's `{"state": "closed"}`), the API takes a `review_state_kind`, the state without what it carries. Reviews closed before closers were kept take theirs from their closed event, which was always written with the state.
  Its author can replace the title and the description until it is closed, with `review edit`, or the description alone with the patch's `{"body": ...}`. The earlier text isn't kept. The user's calls: only the author, not reviewers, though a person then can't edit a review an agent requested; no button on the page; and no event, so an open page shows the new text only when it reads the review again, and `review watch` doesn't mention it.
- **patchset**: a head commit of the branch and its base, numbered from 1 within the review. The word is Gerrit's; it was called a revision, which git uses for anything that names a commit (the user's call). A new patchset is recorded whenever git-nit sees the branch head has moved, so agents don't record patchsets by hand. The base is where the branch forked from the base branch or its upstream (`git merge-base <head> main origin/main`), the user's call: a local `main` is often out of date, and a branch cut from a newer `origin/main` would otherwise show other people's merged changes. Taking both rather than `origin/main` alone keeps unpushed commits on `main` out of the diff too, and works without a remote. git-nit fetches only for pull requests.
  If the base branch is gone when the branch moves, as when the parent of a stacked branch was merged and deleted, the review's base becomes the default base, as GitHub retargets a pull request (the user's call, over keeping the last patchset until someone picks another base). If the parent wasn't merged, its commits are then in the diff. If the default base is gone too, or shares no history with the branch, no patchset is recorded, and git-nit logs a warning. A review of a pull request keeps the base its forge gives.
  The default base is the branch `refs/remotes/origin/HEAD` names, which `git clone` sets, or `main` when it isn't set. The user's call, over a setting of git-nit's own. `git remote set-head origin --auto` sets it, or brings it up to date after the remote's default branch is renamed.
- **thread**: the patchset it was started on, file, side of the diff (old or new), line range, quoted lines, state.
- **comment**: thread, author, body, optional suggested change, and the batch it was submitted in.
- **review comment**: a comment on the review as a whole: author, body, and the batch it was submitted in, if it wasn't published by itself. It has a table of its own, `review_comments`, whichever way it was published, apart from the threads' `comments`, whose thread is then a foreign key that can't be null (the user's calls).

Thread states: `open` → `addressed` (by the author, naming the patchset) → `resolved` (by you), or back to `open` if you reopen it. Only a reviewer resolves or reopens.

## Pull requests

`git nit pr 123` opens a review of a pull request, for reading other people's with git-nit's diff and navigation. It asks the forge for the pull request, fetches its head and base, checks it out as branch `pr/123` in a worktree of its own and opens a review of that branch by the pull request's author. From there it's a review like any other, so `serve` indexes it. The user's call: it checks the code out and builds it, with no question asked beyond the index command's own approval.

- Run again, it brings the open review up to date, and `serve` keeps it so (below).
- It fails rather than lose uncommitted changes, files git doesn't track or commits made in that worktree. With another branch checked out there, only the ref `pr/123` moves. `refs/git-nit/pull/123` keeps the head last checked out, which tells such a commit from one a force push dropped.
- The worktree is `<repo>-worktrees/pr-123`, beside the main checkout. Inside `.git` it would be out of the way, but indexing git-nit's own #171 there lost many OCaml definitions that the same commit has elsewhere; why isn't known. Nothing removes it yet.
- The base is the remote's branch, such as `origin/main`, so a local `main` needn't exist or be up to date. `refs/git-nit/pull-base/123` keeps where it was. For one that was merged or closed, that is where the forge says it was then: a head that is on `main` already has no diff with it, and the branch may be gone.
- A pull request that was merged or closed already can be opened to read, so its review is open. The page and the review list say it was merged or closed, beside its link. One that is closed later closes its review: the review keeps the state the pull request was last in, and closes only when that goes from open to merged or closed.
- A new base branch gives a new patchset, since the diff is another.
- The Conversation tab starts with the pull request being opened, when it was on the forge, then the patchset git-nit first saw, as what was published before the review was opened is older than that.
- Closing the review closes only git-nit's.
- Designed for GitLab as well as GitHub, the user's call. What differs is behind `Forge.Provider.S`: the ref of a pull request's head, and how to ask for one and publish on it. The rest knows a `forge_kind`, a URL and a number, and a repository as a path, since GitLab's groups nest. GitHub is the only provider so far, so nothing yet chooses one by the remote. It goes through `gh`, which holds the credentials.

### Publishing to a forge

Where a review's published contents are read from is behind `Published.S` in `lib/review`: `Local` keeps them in the database, and `Mirror` reads a copy of what the forge has. Publishing on a forge is `Forge_publishing`, which reads the result back, so it isn't part of `Published.S`. Choosing a forge by the remote is agreed and not built.

- Not a second `Store`: its interface is SQLite's transactions, which an API can't give. Drafts, viewed files, patchsets and code indexes stay in the database for both.
- The forge owns what is published. `Mirror` keeps a copy in the database, replaced whole at each sync, so edits and deletions there need nothing of their own, and the page never waits for the forge.
- The copy is the forge's own JSON, which its provider parses when it's read, so there's no storage format of ours to keep in step. It's kept with a digest of the queries that asked for it. After an upgrade that asks for more, the old copy isn't read, and the threads are gone from the page until the next sync.
- Each review there becomes a batch, and its text the batch's review comment. A comment on the pull request as a whole is a review comment without a batch (the user's call): commenting there isn't a review either. So is a comment on a file as a whole, naming the file, since a thread here is on lines. Batches are numbered by time. A thread gets a number when it's first read and keeps it, in `mirrored_threads`, so a draft's reply can't move to another thread when one is deleted.
- What is pending there is left out, as only its author can see it. A dismissed review says so in place of its verdict, which GitHub no longer gives.
- A thread there is on a commit, which may be no patchset here: one from before the review was opened, or between two syncs. The commit is fetched by its id and the lines followed from it as from a patchset. The page links to the commit instead. If the remote no longer has it, the thread is outdated.
- Only a person can publish to a pull request, the user's call: it would appear as written by them. An agent can't draft there either, as what it wrote would never be published.
- What someone may do comes from the forge: which threads they may resolve or reopen, and whether the pull request is their own, which they can't approve. git-nit knows them by their name in git config, not by their login.
- `serve` polls: every 15 s for a pull request whose page is open, every minute for others with an open review, and at once after publishing. New commits come with it, unless its worktree has changes or commits of its own; threads still do, with a warning in the log. A page says which review it shows as it polls for events. GitHub's GraphQL has no subscriptions. `gh event listen`, a preview, reports neither resolved threads nor edited comments and doesn't replay what it missed, so it could only prompt an earlier sync.
- Publishing makes a draft on the forge that only its author sees, then publishes it in one call: a pending review on GitHub, draft notes on GitLab. Either all of it is published or none. What is sent is stored first, in `forge_drafts`, then the draft's id once the forge gives it. If a submit fails or stops halfway, git-nit discards what is still a draft there. If the forge did publish it, a sync finds that by the id and clears what was drafted here, and the next submit says so rather than repeat it, so trying again doesn't post twice. The gap left is a draft whose id never arrived and which the person then submits on the forge.
- Only what was sent is cleared. An entry edited while it was being published stays in the draft with its new text.
- A review comment from the Conversation tab is one call, a comment on the pull request, and is read back after. If the call fails, the page keeps the text and the forge is read anyway: a comment whose answer was lost then shows. Nothing stops the person from sending it again meanwhile, which would post it twice.
- One submit runs at a time in a repository, by a lock on `git-nit-submit.lock` in the git directory. Another fails with `submit_under_way`: waiting would approve twice.
- Each call to a forge is given up on after two minutes, and each fetch after ten, so one that hangs doesn't stop the others.
- Resolving and reopening on GitHub are calls of their own, made after that. One that fails stays in the draft, without the text that was published with it, and is listed in the answer's `failures`. The submit doesn't fail, as the rest is published. Alone, they make no review there, so `submit` gives no batch.
- GitHub takes comments only on lines its diff shows, three around each change, and refuses the whole review for one that isn't. So git-nit refuses such a comment when it's drafted. A thread drafted on an older patchset is published where its lines are now; if they're gone, or the diff no longer shows them, submitting names the entry to discard.
- A draft the person already has on the forge stops publishing, rather than be published with ours. So does one of ours that they added to: it's discarded only if all in it is what we sent.
- Threads there are open or resolved, never addressed.
- The forge is known from the remote's host for `github.com` and `gitlab.com`, and else set as `nit.forge` in git config.

GitLab isn't built, the user's call: the interface is there for it, untried. What it may need to change: approving is a call apart from publishing there, each draft note has an id of its own, and a comment's position needs the base, start and head commits and both of the file's paths. `git nit pr` always asks GitHub until the forge is chosen by the remote.

## Web UI

`git nit serve` starts a server on localhost and opens the browser at it, unless given `--no-open`. One server shows every review in the repo.

The aim is GitHub's pull request review, rebuilt to be fast. If GitHub does something and there's no reason to differ, do the same, so there is nothing to learn.

What carries over from GitHub:

- **Review list**: open reviews with branch, author, and counts of open and addressed threads.
- **Conversation tab**: description, review batches, and threads in order, with the patchset each push made.
- **Commits tab**, and a commit picker on the diff to narrow it to one commit or a range.
- **Files changed**: file tree, unified or split view, expand context, collapse a file.
- **Viewed checkbox per file**, cleared when a new patchset changes that file.
- **Compare patchsets**: "changes since your last review" and any two patchsets.
- **Comments**: on a line or a selected range of lines, in markdown, with `suggestion` blocks the agent receives as a patch.
- **Pending review**: "Start a review" keeps comments as drafts until you submit with Comment, Request changes or Approve; otherwise a comment is published at once.
- **Threads**: reply, resolve, reopen; marked modified when the lines they quote changed in a later patchset, and outdated when they were deleted.

Threads in the diff:

- A thread's lines are followed to the latest patchset through git's diff from the thread's patchset (`git diff -U0`, as GitHub does): lines added or removed above move them, and a change that touches them, or adds lines between them, makes the thread modified, or outdated if all of its lines were removed with nothing in their place. The thread's `anchor` gives where its lines, or those in their place, are now. Within a hunk that is a guess, as git says only which lines became which: as far into the new lines as the thread was into the old ones, or their end. Code moved elsewhere in the file counts as deleted. A rename of the file, as git finds renames by default (`git diff -M`), is followed too, and the anchor gives the path the lines are in now; a deleted file outdates its threads. Rebases are no different: the branch head moved.
- Threads are drawn under the line they end on, on the review's diff at the latest patchset. One whose lines were modified since is drawn there until it's resolved, marked "Modified", with the lines it was started on: the user's call, over leaving it to the Conversation tab as GitHub does, since fixing what a comment asks for usually edits its lines. An outdated thread is only on the Conversation tab. An unresolved thread, or one in your draft, whose lines the diff leaves out opens the gap they're in: its lines are drawn with three lines around them, and what's still hidden on each side expands from them as from a hunk. Resolving it closes them again, but not what was expanded. One in a file the diff doesn't have is only on the Conversation tab.
- A thread can be collapsed to its heading, in the diff and on the Conversation tab, and a resolved one starts so, as on GitHub. Changing its state undoes the reader's choice, so resolving it again collapses it again. The choice is kept only while the page is open.
- New threads are started only on that diff, since a thread is anchored to the latest patchset. Views of one commit or an older patchset are read-only.
- Replies and state changes are made from the thread, in the diff and on the Conversation tab. A thread carries `valid_transitions`, the states the viewer may move it to (by role and state, none once the review is closed), so the page offers only those without repeating the rules.
- "Submit review" in the tab bar publishes the draft as one batch, with an optional comment and a verdict. A review's detail carries `verdicts`, the ones the viewer may use (approve and request changes for reviewers, none once closed), for the same reason. Changes that conflicted at submit, and those the pull request's forge didn't make, are listed in the panel, which stays open for them and while it submits. The draft is read again after, as something may have been drafted meanwhile.
- "Close review" is at the foot of the Conversation tab, as GitHub places "Close pull request" under the timeline. A review's detail carries `valid_transitions`, the states the viewer may patch it to (closed while it's open or approved, for author and reviewers alike), and the button shows only when closed is among them. Closing asks nothing more, as on GitHub; the page updates from the closed event. A closed review's timeline ends, in time order, with "X closed this", as on GitHub.
- Comments publish as on GitHub (the user's call, over drafting everything). With nothing in your draft, a thread's box offers "Reply", which publishes at once, and "Start a review", which drafts it; a new thread's offers "Add single comment" and "Start a review". Once you have a draft, both offer only "Add review comment", which joins it. Resolve, reopen and mark addressed do the same: at once with nothing in your draft, else joining it (the user's call, though GitHub resolves at once either way). The CLI still drafts everything until `submit`.
- The box at the foot of the Conversation tab comments on the review as a whole, as on GitHub. It publishes a review comment at once and leaves your draft pending: the user's call, over submitting the draft with it or adding it to the draft. A review comment isn't a batch: submitting a review is one kind of event and commenting is another (the user's call), so a review comment has no verdict or patchset, and doesn't move "since your last review". A review submitted with only a comment does. On a pull request it's published there, and leaves the draft too.
- Publishing a thread's comment or change at once is the page's doing: it drafts the entry and submits the draft, so it's an ordinary batch with no verdict and the server has no route for it. The user's call, over a route that publishes one entry and leaves the draft. If the submit fails, the entry stays in the draft and the box is emptied, so that sending it again can't make a second one. A batch of only replies and state changes isn't on the Conversation tab's timeline, since it shows in its threads.
- A draft entry's text can be edited until it's submitted, and never after, so what others have read doesn't change. An edit overwrites: the earlier text isn't kept, since nobody else saw it. The user's call, over append-only edits of submitted comments. A thread that is still a draft takes no replies, since editing it does the same.
- A new thread in your draft follows its lines as a published one does: its `start_thread` carries an `anchor`, worked out each time the draft is read, and the diff draws it where its lines are now. It still belongs to the patchset it was drafted on. One the latest diff doesn't draw, because it's outdated or in a file no longer in the diff, is listed in the "Submit review" panel with the lines it was drafted on, to edit or discard before it's published; on a pull request it says that they must be discarded first. The user's call, over listing it on the Conversation tab.
- What is still in your draft when a review closes, as when its pull request is merged, is listed at the foot of the Conversation tab, to read and discard.
- Cmd or Ctrl and Enter does what a box's green button does: in a reply box or a new thread's, publish what you wrote or add it to your review, and the box says which. With Shift as well, it starts a review (the user's call: a single comment is the usual choice).

Viewed files:

- Each person ticks files of the review's diff at the latest patchset as viewed, as on GitHub; a ticked file collapses, and the tab counts "N / M files viewed". Views of one commit or an older patchset don't offer it.
- A file `.gitattributes` marks with `linguist-generated` starts collapsed in every view of a diff, labelled "Generated", as on GitHub, unless it has an unresolved thread there: the user's call, so that it isn't missed. This is decided as the diff is first shown, so a thread that comes later doesn't open the file and move the page. The header of any collapsed file, viewed ones too, says how many unresolved threads it hides, those in your draft included. The attributes are read with `git check-attr --source` (git 2.40 or later) as committed in the diff's newer commit, the user's call, for deleted files too, so marking a file takes effect in the review that does it. Git adds your own, in `.git/info/attributes` and `core.attributesFile`. `linguist-vendored` is ignored, as it only affects GitHub's language statistics.
- Ticking sends the file's path (the new path, or the old one for a deleted file) and the blob ids of the diff the page shows, one for each side the file is on: `PUT /api/reviews/:id/viewed/:path` with `{"added": new}`, `{"deleted": old}` or `{"changed": {"old_blob": old, "new_blob": new}}`. The user's call: the body is a variant rather than two optional ids, so a tick with neither can't be written; `changed` covers every file on both sides, renamed, copied or of another type as well as modified. The rows keep the two nullable columns, and one with neither fails to read. The server stores that row per review and viewer, without asking git, and `GET` returns the viewer's rows. The page shows a file as viewed when a row for its path has the ids the file has in the diff on screen, so a patchset that changes the file clears the tick and one that reverts it brings it back. Unticking deletes the row. The user's call: the page compares ids, which is trivial, and the row records exactly the version the viewer saw. The server doesn't check the path or ids against the review's diff.
- Viewed files are a resource of their own, `/api/reviews/:id/viewed`, rather than part of the diff, because the diff is named by commits and cached as unchanging while ticks are per person and change. The page reads them once per review, beside the diff; a new patchset needs no new read, as the rows don't depend on it. A path in a URL is percent-encoded segment by segment.
- Ticking works on a closed review too, as on GitHub. There's no CLI command for it for now.
- `toggle-viewed` (`v`) ticks or unticks the file at the top of the screen, and keeps its header there. It's available only where the checkbox is offered.
- A tick or untick whose request gets no answer (the network failed) or a server error (5xx) is tried twice more, after 250 ms and then 500 ms. A client error (4xx) won't change on a retry, so it fails at once: the user's call. The page tells them apart by type (`NoAnswer`, and `ApiError` with its `fault`, in `web/src/lib/failure.ts`), not by message. If the last try fails too, or the error isn't one to retry, the checkbox and the file go back as they were, with no message: the user's call, as it's an edge case. Until the request finishes the checkbox shows what was asked.

Where it should be better:

- **Fast.** Everything is local: no page loads between tabs or files, the whole diff is served at once and rendered as you scroll, syntax highlighting is done once per patchset and cached. Switching files or patchsets should feel instant.
- **Keyboard first.** Next/previous file, hunk and thread; comment, reply, resolve, mark viewed and submit without the mouse, with `?` listing the keys.
- **Live.** Replies, addressed threads and new patchsets appear without reloading.
- **Addressed threads** (see Model) show the author's claim next to the part of the patchset diff that answers it, with resolve and reopen in one key.
- **Big diffs don't give up.** No "load diff" placeholders or hidden files.

### Keys

Every key the page answers to is an action with a stable name (`next-file`, `toggle-file`, `help`; the list is `key_action` in `lib/model/api.atd`) and a default key. The user's call, proposed in the keyboard-shortcuts PR: they're rebound in git config, so a binding can be global or for one repository, with no config file of git-nit's own:

```ini
[nit "keys"]
    next-file = ctrl+down
    help = H
```

- A key is one character as typed (`j`, `J`, `?`) or a key's name (`enter`, `escape`, `pageup`, ...), after any of `ctrl+`, `alt+`, `shift+` and `meta+`. Shift goes only with a named key: a character says itself whether it needs shift, so `J` rather than `shift+j`. No sequences of keys (`g c`) for now.
- `git nit serve` reads `git config --get-regexp '^nit\.keys\.'` once at startup, where a repository's setting overrides a global one as usual, and serves every action's key at `/api/keymap`. A setting that names no action, a value that names no key, or two actions on one key is an error, and `serve` refuses to start with it (exit 1 and the error's JSON) rather than warn and ignore it. To change keys, restart `serve`.
- The page dispatches from one place (`web/src/ui/keymap.ts`). Keys typed in an input or textarea go to it; Escape leaves it. Each part of the page handles the actions that make sense while it's shown, and `?` lists them all.

### Themes

The themes are `github-light`, `github-dark`, `solarized-light` and `solarized-dark`. The user's call: they're separate themes, one chosen for the system's light setting and one for its dark, in git config as the keys are:

```ini
[nit "theme"]
    light = solarized-light
    dark = solarized-dark
```

- The defaults are GitHub's. Either setting takes any theme, so a dark one in both keeps the page dark.
- `git nit serve` reads them once at startup and serves them at `/api/themes`. A setting that names no appearance, theme or colour, or a value that isn't one, is an error, and `serve` refuses to start with it, as for keys, even in a theme that isn't used. The page follows the system's setting as it changes.
- The built-in themes are files in `lib/review/themes/`, built into the binary. Each has the same JSON as `/api/themes`, and git-nit fails as it starts, and so do its tests, if one leaves out a colour.
- `/api/themes` gives each appearance's theme whole: whether it's light or dark, and every colour. The page sets them on the root element as CSS variables, for itself and for highlighted code. The user's call: the page doesn't know which themes are built in, or what a theme of your own is based on.
- No colour is written in a stylesheet: each is a theme's, or mixed from a theme's, and a test checks it. An avatar's hue comes from the person's name, and the rest of its colour from the theme's accent.
- You can make a theme of your own. The user's call: its colours are in git config, as the keys are, over a file of CSS or an import of VS Code's themes.

  ```ini
  [nit "theme"]
      dark = mine
  [nit "theme.mine"]
      base = solarized-dark
      background = "#1a1b26"
      syntax-keyword = "#bb9af7"
  ```

  - `base` is a built-in theme. It gives the colours the theme doesn't set, and says whether the page is light or dark. Without one, it's the default of the setting that uses the theme: `github-light` for `light` and `github-dark` for `dark`. A theme can't have a built-in one's name.
  - The colours are the fields of `theme_colours` in `lib/model/api.atd`, which says what each is for. They're named for what they colour rather than for the first thing that used them (`success`, not `open`), and the CSS variables have the same names. Renaming one breaks people's settings.
  - A colour is written in hex: `#rgb`, `#rrggbb` or `#rrggbbaa`. Git takes an unquoted `#` in the file to start a comment, so it needs double quotes there; `git config` adds them itself.
- The Solarized themes keep its backgrounds and hues but not its low contrast, which reads as flat and muddy in a diff: stronger body text and comments, accents darkened on light and orange and cyan lightened on dark, a darker green for buttons, and solid backgrounds for changed lines.

- Todo: make as much as possible a link, so every button goes somewhere: a file, a line, a thread, a commit, a patchset or a comparison has a URL, and the page's state (a collapsed file, a filter) is in the URL where it makes sense.
- Expanding context works as on GitHub: each hunk's header has controls for the unchanged lines above it, and a row below the last hunk for the rest of the file; each click shows 20 more lines down from the hunk above or up from the hunk below, or the whole gap when no more than 20 are left. A gap shown whole loses its header. The lines come from the new side's blob, fetched once by the page for both this and highlighting. Which gaps are open isn't kept: it's lost on reload or a new patchset, and isn't in the URL.
- The Files tab draws the diff unified (the default) or split, old side beside new, switched in its toolbar and kept in the URL as `?diff=split`. In the split view an unchanged line is on both sides and each run of deleted lines is beside the run of added lines after it, paired as for marking words; a side is blank where its run is shorter. The choice isn't remembered beyond the URL.
- The diff's files are ordered by path, as on GitHub, or by dependencies: each file after those of the diff it uses, by the code index of the commit the diff is to. The user's idea, so that what a file uses has just been read. A switch above the file tree changes both the tree and the diff.
  - Files are gone through by path, and what each one uses comes just before it. A directory's files stay together, and so do those of one name up to its first dot (`a.ml`, `a.mli`, `a.test.ts`), whether or not the index links them. Files that use each other, and those the index doesn't know, need no rule of their own.
  - The order is a resource of its own, as the diff is cached as unchanging and an index can come later. The page reads it as soon as there is an index, so that switching is instant, the user's call. Until then the switch is disabled.
  - The browser remembers the choice. An index that comes while the diff is open doesn't reorder it until the switch is clicked, so that files don't move while they are read.
- Long lines always wrap, unified and split, and a wrapped line shows its number once, beside its first row. There is no setting to scroll sideways instead: the user's call, since a sideways scroll of a split diff pushes one side out of view. A row of lines is measured once drawn; until then its height is estimated from the line's length and the column's width, so jumping to a far line lands on it.
- The Files tab can show any range of commits, at `/reviews/<id>/files/<from>..<to>`, with a bar naming it (a commit of the review, a patchset, or two commits) and a link back to the latest patchset. A commit in the Commits tab links to its own changes, from its first parent; a patchset in the sidebar to its base..head, and "pushed patchset N" in the timeline to what that push changed, from patchset N-1's head (patchset 1 to its base..head); a thread to its line in the patchset it was started on.
- The Files tab's bar has a patchset picker, for "compare patchsets" above: the latest patchset (the default, and the only view where threads are started and files ticked viewed), "since your last review", "changes since patchset N" for each older patchset, and patchset N..M for any two. The changes since or between patchsets are from one patchset's head to the other's, so the URL is still `<from>..<to>` of commits, and the bar names a range by the patchsets whose heads it joins (the newest one, if the branch came back to a head). "Since your last review" starts from the patchset your last review was on, which its batch records; it isn't offered when you've submitted none or your last was on the latest patchset. A batch of only replies and state changes doesn't count, so answering a thread doesn't move it. The page finds it from the review's batches and who it acts as, both of which it already reads, rather than from a field of its own.
- When a patchset is pushed while the Files tab is read, the new diff takes the old one's place by itself, and what is read stays where it is on the screen. The user's call, over leaving the old diff up until a click: the page never shows an outdated diff.
  - The row kept is the first on screen that is in both diffs, or else the nearest above, then below. Lines are matched by their text, with a diff of the lines each file draws, so no request is needed. The same goes for a comment that someone else publishes. At the very top of the page nothing is kept, so a new first file shows.
  - Files stay collapsed or open, except that one ticked viewed opens when it changes. Expanded lines stay expanded if the file's old side is the same. An open comment box moves with its lines, or to the nearest one left, and keeps the caret, and the focus if it had it.
  - A notice in the corner of the review's page says which patchsets were pushed, with a link to what they changed since the one shown before. It stays until it is dismissed or followed, and covers the page rather than moving it.
- Comparing two patchsets whose bases differ, as after a rebase onto a newer base: the user's call (option C) is to diff the two heads as for any two patchsets, with a notice above the files saying the base moved between them, from which commit to which. A file of that diff that neither patchset's own diff (base..head) has, on either side, wasn't changed by the author, only by the base, so it's hidden, with a count and a link to show it (`?base=shown`). A file both the base and the branch changed is shown with the base's changes too. The page works this out: it already has each patchset's base and head, the two own diffs are ones it can ask for and are cached as unchanging, and the rule compares paths, so a server field would add a route for no new fact.
- A branch without a live review has a "Request review" form on its page, as GitHub's "Open a pull request": a base branch (the branch's base, the default base unless it has a review), a title and a markdown description, filled from the commit when there is only one, as GitHub fills them. The user's call: it's requested by you by default, or by an agent you name, on its behalf, so you can then review it yourself; the name field suggests the names that have acted as agents (`/api/authors`) and takes a new one. The server still acts as you for everything else; `POST /api/reviews` takes an optional `author` for this. A name that acted as the other kind fails as it does on the CLI, and the form shows the error. After the request the page goes to the new review. A branch with a live review links to it instead.
- The form is open at `/branches/<name>?request=open`, so other pages link to it: "Request review" is on each row of the list of branches that has no live review and has commits its base lacks, or whose base doesn't exist. The review list has a "Request review" button too, which goes to the list of branches to choose one, and says so when there are no reviews yet. Cancelling the form replaces the page in the browser's history, so Back goes to where you came from.
- The app bar starts with the repository's name, which links to the reviews and has its path as the tooltip, not with git-nit's own name (the user's call). The browser tab's title starts with it too, so tabs on two repositories can be told apart. The name is the directory its `.git` is in, so it's the main checkout's from any worktree; the page takes it from the common dir at `/api/repository`.
- Branches have pages: `/branches` lists the local branches, the most recently committed first, each with its last commit, how far it is ahead of and behind its base, and its review; `/branches/<name>` shows a branch's commits that aren't on its base. A branch's name anywhere links to its page, and the app bar links to the list.
- A commit has a page of its own at `/commits/<oid>`: its message, author, parents and its changes from its first parent, drawn as the Files tab draws a diff. An oid in a review's timeline or Commits tab links to it; a commit's subject in the Commits tab still links to its changes within the review.
- A file of a diff has a URL fragment naming its path (the new one when it has two), and a line adds its side and number, `L` for old and `R` for new: `#src/io.ts`, `#src/io.ts:R12`. Opening one scrolls to it and marks the line, and clicking a line number links to it without scrolling. GitHub names files by a hash of the path; a path can be read and typed.
- Within a line, the words that changed are marked: each run of deleted lines is paired line by line with the run of added lines after it, and the pair is diffed by word (jsdiff). A pair with little text in common reads as a rewrite and isn't marked.
- Copy buttons, as on GitHub, are beside branch names, commit ids and file paths at the head of a page, in lists of branches and commits, and in a diff's file headers. A commit's copies the full id. A block of code in markdown or the hover card has one in its corner, shown on hover or focus, and always on a touch screen. Dense places, such as the timeline, the sidebar and the review list, have none. Once clicked, the icon is a tick for a moment.
- Descriptions and comments are markdown, rendered by micromark with GitHub's extensions (tables, strikethrough, task lists, autolinks, footnotes) and styled like GitHub's. Raw HTML in the source is never rendered: comments and plain tags such as `<details>` and `<br>`, which pull request templates and bots write, are dropped and their text kept, an `<img>` is treated as an image, and any other tag is shown as text. Links open in a new tab with `rel="noopener noreferrer"`; a `javascript:` or other unsafe URL is dropped. Images aren't loaded but shown as a link to the image, so reading a review fetches nothing from elsewhere. Task list checkboxes are read-only. A fenced block is highlighted in the language its info string names (`ocaml`, `ts`), with the classes and colours of a diff, so it looks like the same code in a diff; a block with no language or one no grammar has stays plain. The text shows at once and the colours arrive when the worker answers, without moving anything.
- The boxes that comments, replies and request descriptions are written in highlight their markdown as you type, fenced code in its language. The user's call: tree-sitter for all highlighting, a textarea over highlighted text, and no editor library such as CodeMirror. One component, `MarkdownEditor` (`web/src/threads/editor.tsx`): a textarea keeps the text, caret, selection and undo, with its text transparent, over a pre with the same font, box and wrapping that draws the text in the diff's capture classes, scrolled with it. Colours only: bold, italics or another size in the pre would move its text off the caret. The box is monospace, as comments often hold code, whose indentation then lines up as it will when rendered. Each change sends the text to the highlight worker; only the latest request's answer is drawn, and until it arrives the previous colours stay on the lines they reach, so typing doesn't flicker.
- Keys in the box, as on GitHub: Cmd or Ctrl and B or I wrap the selection in `**` or `_` (with nothing selected, they insert the pair with the caret between); pasting a URL over selected text makes the text a link to it; Enter in a list item starts the next item (the same bullet, the next number, an unticked box in a task list), and on an empty item ends the list. The items after aren't renumbered. Each edit goes through `document.execCommand("insertText")`, deprecated but the only way that keeps the browser's undo, which setting the textarea's value clears. The edits are pure functions from the text and selection to the edit (`web/src/threads/editing.ts`). They aren't actions in the keymap, so they aren't rebound in git config: keys typed in a textarea go to it, never to the page's actions, and Cmd or Ctrl and Enter still submits.

### Web API

`git nit serve` listens on 127.0.0.1 and prints `{"url": ...}`. The port is `--port`, else git config's `nit.port`, else any free one, which it then sets as `nit.port` in the repository's own config (`git config --local`, shared by its worktrees), so the address stays the same from run to run: bookmarks keep working, and the page's local storage, which is per origin, is kept. The user's call: a remembered port rather than a picked one each time. If the port is taken, `serve` asks what holds it for `/api/repository`, waiting up to 2 s: if it's git-nit serving the same repository (the same git common dir, so any of its worktrees), `serve` prints that server's `{"url": ...}`, opens the browser there unless given `--no-open`, and exits 0 rather than start another. The user's call. Anything else on the port (not git-nit, or git-nit for another repository) and `serve` fails with `port_in_use` and its port rather than pick another; a `nit.port` that isn't a port fails with `invalid_port`. Then it opens the browser there, with `open` on macOS and `xdg-open` elsewhere, unless given `--no-open`; what that command prints goes to stderr, so stdout has only the URL, and if it fails the server logs a warning and keeps serving. It acts as one person for its whole life, found as the CLI finds its caller. Routes return the same JSON as the CLI, and errors the same object, with an HTTP status for their kind (404 not found, 403 role or origin, 409 conflict, 422 a check on the input, 400 a malformed request). Submitting an empty draft (`nothing_to_submit`) is a 409: the request is well formed, but the review's state has nothing to submit. The user's call.

```
GET    /api/me                                Author                     // who the server acts as
GET    /api/repository                        Repository                 // its git common dir
GET    /api/authors                           Author[]                   // every name that has acted, by name
GET    /api/reviews?state=&sort=&direction=&after=&limit=   ReviewPage   // newest first
GET    /api/reviews/counts                    ReviewCounts               // how many are in each state
POST   /api/reviews                           ReviewRequest -> Review    // request a review of a branch
GET    /api/reviews/:id                       ReviewDetail
PATCH  /api/reviews/:id                       ReviewPatch -> Review      // {"state": "closed"}, {"body": ...} or both
GET    /api/reviews/:id/threads?state=        Thread[]
GET    /api/reviews/:id/threads/:n            Thread
GET    /api/reviews/:id/draft                 Draft
POST   /api/reviews/:id/draft/entries         DraftRequest -> DraftEntry // start_thread, reply or set_state
PATCH  /api/reviews/:id/draft/entries/:entry  DraftEntryPatch -> DraftEntry // replace its text
DELETE /api/reviews/:id/draft/entries/:entry  Draft
POST   /api/reviews/:id/batches               BatchRequest -> Submitted  // submit the draft
POST   /api/reviews/:id/comments              ReviewCommentRequest -> Commented     // comment on the review as a whole, leaving the draft
GET    /api/reviews/:id/viewed                ViewedFiles                // the files you have viewed
PUT    /api/reviews/:id/viewed/:path          FileBlobs -> ViewedFiles   // the path may hold slashes
DELETE /api/reviews/:id/viewed/:path          ViewedFiles
GET    /api/commits/:oid/index                IndexState
POST   /api/commits/:oid/index                IndexState                 // index it next, as it is being viewed
POST   /api/commits/:oid/index/retry          IndexState                 // index it again, if that failed
GET    /api/commits/:oid/index/log            text, streamed             // what the index command printed, and prints until it ends
GET    /api/events?after=&limit=              EventPage
GET    /api/events/latest                     EventPage, empty
GET    /api/commits?from=&to=                 Commit[]                   // from..to, oldest first
GET    /api/commits/:oid                      Commit
GET    /api/commits/:oid/files/:path          FileVersion                // the path may hold slashes
GET    /api/commits/:oid/definition?path=&line=&character=       Location[]
GET    /api/commits/:oid/declaration?path=&line=&character=      Location[]
GET    /api/commits/:oid/references?path=&line=&character=       Location[]
GET    /api/commits/:oid/implementation?path=&line=&character=   Location[]
GET    /api/commits/:oid/hover?path=&line=&character=            SymbolDocs[]
GET    /api/branches?direction=&after=&limit= BranchPage                 // newest commit first
GET    /api/branches/:name                    BranchDetail               // the name may hold slashes
GET    /api/diff?from=&to=                    Diff
GET    /api/diff/order?from=&to=              string[]                   // its files' paths by what they use, once `to` is indexed
GET    /api/blobs/:blob                       the file's bytes
GET    /api/keymap                            Keymap                     // read from git config at startup
GET    /api/themes                            Themes                     // read from git config at startup
```

- Resources, not verbs: a thread's state isn't patched, because a change is a draft entry until its batch is submitted, so drafting one is adding an entry and submitting is creating a batch. The CLI has verbs (`thread resolve`, `draft submit`); both go through one `Drafts.set_state`, and any state change can carry a comment.
- Only for the browser on this machine: a request must name the server in `Host` (127.0.0.1 or localhost and its port), which stops DNS rebinding, and a request with an `Origin` must come from the server's own pages, which stops other sites posting to it. No token: any process running as you can open the database anyway.
- A variant whose every case has a record (a draft entry's action, a draft request, an event) is that record's object with a `kind` field: `{"kind": "start_thread", "path": ...}`, as Serde's internally tagged enums are. The other variants with payloads keep one key, their kind, as `{"current": {...}}` or `{"added": "<blob>"}`, since some of their cases have no payload or one that isn't an object, which leaves no room for a `kind`. In `api.atd` the first are `<ts tag="kind">` with the `Kind_field` adapter for OCaml, and the others `<json repr="object">` with atdgen-runtime's `One_field`. atdts has no such `tag`: `nix/atdts-tag-field.patch` adds it, and refuses a variant with a case that isn't a record. If a new atd breaks the patch, the build of atdts fails. `web/src/api.test.ts` reads the real server's JSON with the generated TypeScript, so the two sides can't drift apart unnoticed.
- Diffs are computed by the backend with `git diff` (renames found, three lines of context) and sent whole, for git's rename detection and diff algorithm. As in GitHub's API, each file's facts (status, paths, modes, blobs) are typed fields and its lines are the unified diff text from the first `@@`, which the page reads with `parse-diff`: the patch format is a structure of its own, and libraries read it. Commits, diffs and blobs are named by object ids rather than by review, so the page asks for any range it needs (a patchset, one commit, two patchsets), and their answers never change, so they're cached as immutable.
- Branches are local branches, each compared with its base: the base of its open or approved review, or else the default base (see Model), as for `review request`. A commit on the base's upstream counts as on the base. A branch's detail lists its commits that aren't on its base. An unknown branch, like an unknown commit, is a 404.
- Reviews and branches come in pages, 30 to a page unless `limit` says otherwise. The user's call, as is newest first; threads and commits come whole, oldest first, as the review page needs all of them. Reviews are ordered by when they were requested (`sort=created`) or by their last patchset, batch, review comment or closing (`sort=updated`), and `direction` is `desc` or `asc`. A page has a `next` cursor unless it's the last, to give as `after`.
  - A cursor holds the time and id of the page's last review rather than a number of rows to skip, the user's call: the query seeks to it in an index however far down the list it is, and a review requested meanwhile doesn't shift the pages. It holds for the sort it came from, and another is an `invalid_query`. By `updated`, a review that changes between two pages moves, so it can come twice or not at all.
  - `reviews.updated_at` is there so that an index can order by it. A trigger on `events` writes it.
  - Branches are git's, so there is no index of them: every head is read to order them, but only the page's are compared with their bases. A cursor holds a head's time and the branch's name.
  - The number of reviews in each state, for the page's tabs, is a resource of its own, as counting them on each read would read the whole index. `review_counts` keeps the numbers, and triggers on `reviews` update them, so that nothing can change a state without them. The user's call, to keep the numbers without the reads.
- Live updates are polled: the page reads `/api/events/latest` before it loads anything, then asks for events after that position every second or two. Events are the whole repository's, yours included, and don't move `review watch`'s read cursor, so tabs don't take each other's events. Reading events also checks branches for new patchsets, at most every 2 s. Long polling or SSE could come later over the same positions.

## CLI

Anyone can use the CLI, as author or reviewer; it's what agents use. Commands are `git nit <resource> <verb>`, the user's call: `review`, `thread`, `draft` and `index`, each with its verbs, so a name says what it acts on. Publishing is `draft submit`, as the draft is what it publishes. `serve`, `skill` and `version` act on none of these, so they have no resource.

Every command on a review, a thread or a draft, except `review request` and `review list`, takes the review id as its first argument: an agent may run in any worktree or branch, so nothing is guessed from the working directory. Review ids are small numbers per repo; thread numbers are per review, so a thread is `<review> <thread>`.

To act on a repository in another directory, use git's own `-C`, before `nit`: `git -C ../other nit review list`. Git changes directory before it runs `git-nit`, so there is no `-C` of our own, and a relative path such as `-F`'s is read from that directory. The user's call.

Every command prints its result as text, for people, or as JSON: `-o text` or `-o json`, or without `-o`, text when stdout is a terminal and JSON when it isn't, so agents and pipes get JSON without asking. `index setup` prints text without `-o` wherever its stdout goes, the user's call, as its text is a shell command to evaluate, as in `eval "$(git nit index setup)"`. On a terminal it adds a note on stderr that nothing is set yet. `version` has no `-o`: it prints the version alone. Text is for reading, not parsing, and may change; what's below is the JSON. In text, a failure's message goes to stderr, times are to the minute in UTC, and control characters in what people wrote are shown as `?`, so a comment can't drive the terminal.

As JSON, a failure exits 1 and prints one object with a stable code, the facts as typed fields and a message for people, as rustc's JSON diagnostics do: `{ "error": "invalid_thread_transition", "thread": 2, "from": "resolved", "to": "addressed", "message": "..." }`, on stdout. In text it exits 1 too. A mistake on the command line itself (an unknown flag, lines that aren't numbers) is reported by the argument parser, as text on stderr with exit 124.

### Commands

Written as an OCaml interface: a value for each command, with `_` for the space in its name, returning what is printed. A labelled argument is a flag, and the others are positional. The types are in `lib/model/api.atd`, with a doc comment on every field, except those defined here and `review_sort`, `direction`, `lines`, `position`, `position_encoding` and `event_filter`, which are only arguments.

```ocaml
val review_request :
  ?body:string -> ?base:string -> ?head:string -> string -> review
(** Takes the title. [base] is the default base unless given, and
    [head] the current branch. *)

val review_list :
  ?state:review_state_kind ->
  ?sort:review_sort ->
  ?direction:direction ->
  ?limit:int ->
  unit ->
  review_summary list
(** [sort] is [created] by default, or [updated]; [direction] is [desc] by
    default, or [asc]. Every review without [limit], so that an agent doesn't
    miss one without knowing. *)

val review_show : review_id -> review_detail

val review_watch :
  ?once:bool -> ?filter:event_filter -> review_id -> watch_event Seq.t
(** One JSON object per line, or as text. *)

val review_edit : ?title:string -> ?body:string -> review_id -> review
(** Replaces the title, the description or both; at least one is needed. Author
    only. *)

val review_close : review_id -> review
(** Author or reviewer. *)

val pr : int -> review
(** Opens a review of the pull request with this number, or brings its open one
    up to date. *)

val thread_list : ?state:thread_state -> review_id -> thread list
val thread_show : review_id -> thread_no -> thread

(** {1 Drafts}

    Nothing is seen by others until {!draft_submit}. *)

val thread_start :
  ?side:side ->
  ?suggestion:string ->
  body:string ->
  review_id ->
  path ->
  lines ->
  draft_entry
(** [side] is [new] by default. *)

val thread_reply :
  ?suggestion:string -> body:string -> review_id -> thread_no -> draft_entry

val thread_address : ?body:string -> review_id -> thread_no -> draft_entry
(** Author only. *)

val thread_resolve : ?body:string -> review_id -> thread_no -> draft_entry
(** Reviewer only. *)

val thread_reopen : ?body:string -> review_id -> thread_no -> draft_entry
(** Reviewer only. *)

val draft_show : review_id -> draft

val draft_edit : body:string -> review_id -> draft_entry_id -> draft_entry
(** Replaces the text. *)

val draft_discard : review_id -> draft_entry_id -> draft

val draft_submit : ?verdict:verdict -> ?body:string -> review_id -> submitted
(** [verdict] is [comment] by default; the others are for reviewers only. *)

(** {1 The code index}

    See Code navigation. *)

type index_approval = { command : string; approved : bool }

val index_allow : unit -> index_approval
(** Let the command in [.git-nit] run. *)

val index_deny : unit -> index_approval

type indexed = {
  commit : oid;
  files : int;
  occurrences : int;
  errors : index_errors option;  (** What the indexer found wrong in files. *)
}

val index_run : unit -> indexed
(** Runs the command and stores the commit's index. *)

type index_command = {
  command : string;
  set_in : string;  (** [.git-nit] or [git config]. *)
  permission : string;  (** [allowed], [denied] or [unanswered]. *)
}

val index_show : unit -> index_command

type index_setup = { command : string; git_config : string }

val index_setup : unit -> index_setup
(** Suggests a command, and what sets it. With [--apply] it sets the command, and
    returns an [index_command]. *)

(** These look up the name at a position in the commit checked out.
    [position_encoding] is [utf-16] by default. *)

val index_definition :
  ?position_encoding:position_encoding -> position -> location list

val index_declaration :
  ?position_encoding:position_encoding -> position -> location list

val index_references :
  ?position_encoding:position_encoding -> position -> location list

val index_implementation :
  ?position_encoding:position_encoding -> position -> location list

val index_hover :
  ?position_encoding:position_encoding -> position -> symbol_docs list
```

On the command line these are `git nit <resource> <verb> <positional args> [--flag value]`, with bodies as `-m`, e.g. `git nit thread start 3 src/io.rs 40-45 -m "..."`. `lines` is `42` or `40-45`, and `position` is `PATH:LINE:COL`, with the path from the repository's root.

### `review watch`

- Streams what others publish on the review, one event per line, until the review is closed or the caller stops it. Drafts are never seen.
- An event is one thing someone did: a comment on a thread or on the review, a thread moved, a verdict, a patchset or the closing. A batch is an event for each thing it did, with its number on each, so a reader needn't work out what is new. The user's call, over printing batches: each line can be read, and filtered, by itself. An event has only what is new, and names its thread by number: the user's call, over sending the thread each time, which repeated its conversation on every line. `thread show` has the context.
- On a pull request it gives only patchsets and the closing: the copy of the forge's comments is replaced whole, with no event for each. An agent can't write there, so has nothing to answer.
- The log and the web API keep batches whole; `watch` splits them as it prints. A comment on the review is a `review_comment` event whether it came with a batch or by itself, and has no `batch` in the second case; the log has an event of its own only for one published by itself.
- `--filter` (`-F`) prints only the events that pass a query on their JSON, such as `.kind != "resolved"` or `select(.kind == "comment")`: those it gives anything for but `false` and `null`. The language is [query-json](https://github.com/davesnx/query-json)'s, which is close to jq's: the user's call, over a small language of our own like Kubernetes selectors, which knew only the kind and the author. It is an OCaml library (`nix/query-json.nix`). The query is only parsed before watching: it fails on an event that lacks a field it names, unless written `.field?`, and `watch` then stops with the error and leaves the event unread. A mistyped kind just never matches. What doesn't pass is skipped for good and doesn't end `--once`; the review closing ends `watch` whatever the filter.
- Each author has a read cursor per review, moved past each batch, review comment, patchset or closing once it's printed, so nothing is missed between calls: unseen events come out first. If `watch` is stopped partway through a batch, the whole batch is printed again.
- `--once` prints the events that are waiting, or blocks until there is one, then exits. That's for callers that can only run a command to completion; one that can follow a stream, such as Claude Code's Monitor tool, runs plain `review watch`.
- Reads the database directly; `git nit serve` needn't be running.

Everything done on a review from the command line (new threads, replies, changes of state) is a draft until `draft submit` publishes it as one batch, author and reviewer alike. So others see a coherent set of changes, and `review watch` prints a batch's events together. The author can start threads too, to ask for attention on particular areas, as on a GitHub issue. Only the author marks threads addressed; only a reviewer resolves, reopens, approves or requests changes. As on GitHub, the author can't approve or request changes on their own review, and the author or any reviewer can close it; since everyone but the author is a reviewer, anyone can close an open or approved review. Approving changes nothing but the review's state; the author sees it through `review watch` and decides what to do, e.g. open the PR.

`git nit skill` prints a skill that teaches agents this loop. It is embedded in the binary, from `bin/skill/SKILL.md`, so that it matches the commands installed. It has no `-o`: it prints the file alone, to be redirected to where an agent reads its skills. It has the agent run `serve` and `review watch` by itself once it has requested a review, the user's call, so that a person only has to ask for the review.

## Logs

- `Logs` is the library, which Caqti and cohttp-eio also log with. `git-nit` and `lsp2scip` write logs to stderr, so stdout has only results.
- `-v` shows info, `-vv` debug and `-q` nothing. `--verbosity` and `--log-format` (`text` or `json`, one object a line) can also be set as `GIT_NIT_LOG` and `GIT_NIT_LOG_FORMAT`, or `LSP2SCIP_LOG` and `LSP2SCIP_LOG_FORMAT`. The default is warnings, as text. The user's call.
- Info is for what changed: a review requested, an entry drafted, a batch submitted, a new patchset, a migration, an index written. Reading logs nothing at info. The server adds the requests it refuses and those that take over a second.
- Debug is for how: each git command, git object read, SQL statement, request and indexed file, with how long it took.
- `lsp2scip` shows how many files it has indexed out of the total unless given `-q`. On a terminal it's one line on stderr, rewritten in place below any logs and cleared at the end. Elsewhere, as in `serve`'s `git-nit-index.log`, or with `--log-format json`, it's a log at the `app` level, which every level but `-q` shows: the first, the last and at most one every 5 s between.
- What people wrote (titles, comments, SQL values) is never logged, at any level.
- What the server logs while answering a request carries the request's number.
- The libraries we use are held to warnings, since cohttp-eio logs whole requests at debug and each connection at info.
- An operation's failure isn't logged by the CLI, which already prints it.

## Syntax highlighting

Done in the frontend with tree-sitter (web-tree-sitter, in a web worker), not TextMate grammars.

- Highlight the whole old and new file, then lay the tokens over the diff lines; a hunk on its own can start inside a comment or string. The lines a thread quotes are coloured the same way, from the whole file in the patchset the thread was started on.
- A text that isn't a blob, such as a fenced block in a rendered comment or a comment being written, is highlighted by its language's name (`highlightCode` in `web/src/highlight/highlight.ts`), the same way and in the same worker. It is cached by grammar and text, the last hundred texts of each grammar, so a comment drawn again, or a preview redrawn as you type outside a block, isn't highlighted again.
- The backend only serves file contents by blob hash. Highlights are cached by blob hash, since a blob never changes, and the language `.gitattributes` gives the file.
- Grammars are built by nix (`nix/grammars.nix`): a repository's released `.wasm` where it publishes one, otherwise built from nixpkgs with its wasm32 toolchain (Nix, for now), or from the repository at a pinned commit with the same toolchain where nixpkgs hasn't got it (Clam). The highlight queries are each repository's own, at the same version, unless its own are missing or thin: then nvim-treesitter's, pinned by commit, if they use no Neovim-only features (directives or predicates web-tree-sitter doesn't evaluate). Their `; inherits:` lines are resolved by joining the files, the inherited first, as TypeScript's are with JavaScript's. They aren't embedded in the binary but served from R2 at `https://git-nit.andyyu.io/grammars/`, as `<lang>/<version>/parser-<hash>.wasm` and `highlights-<hash>.scm`; the hash changes with the bytes, so each file can be cached forever. `web/src/grammars.lock.json`, a committed copy of the build's lock (the `grammars-lock` flake check keeps it in step), maps each language to its files, so the page loads a grammar only when a diff has a file in that language. Without the network, diffs show without highlighting.
- CI uploads the grammars (`nix run .#publish-grammars`) with a token for the bucket only, and pushes their build to the Nix cache (nix-cache.andyyu.io). Its secrets are set by `~/.dotfiles/terraform/github/git-nit.tf`; the bucket and its domain are `~/.dotfiles/terraform/git-nit`.
- A file's language is found by its name, against regular expressions anchored to the whole file name (`(Docker|Container)file(\..+)?`, `(GNU)?[Mm]akefile(\..+)?`), then its extension, then, for a file without an extension, the interpreter on its `#!` line (through `env`, without a version: `python3.12` is `python`). The rules are with each grammar in `nix/grammars.nix`; the worker applies them (`web/src/lib/filetype.ts`). When none of these finds one, it is the language `.gitattributes` gives with `linguist-language`. The user's call, over following it always as GitHub does: a repository names a stand-in there for a language GitHub doesn't know, such as `C++` for Clam, which we may know. So it can't correct a language we do find, such as C for a `.h` file.
- A language as people and queries name it, such as a code fence's info string (`ocaml`, `ts`, `sh`) or an injection's language, is found by a grammar's name or one of its aliases (`shell` is bash, `golang` is go), then its extensions, ignoring case. Aliases are with the grammars in `nix/grammars.nix`, and the build fails on a name two languages share.
- A file is one tree-sitter layer per language: its own, and the languages its grammar's injection queries (`injections.scm`, the repository's own, where it has one) say are embedded in it: a markdown fence's code by its info string, markdown's inline content (the `markdown-inline` grammar), HTML's script and style, JavaScript's tagged templates (`html`...``), Nix's build phases as bash. The worker follows tree-sitter's conventions: `injection.language` (set, or captured text, looked up as a name people write), `injection.content`, `injection.combined` (all of a pattern's matches for a language parsed as one document) and `injection.include-children`. Without include-children an injection leaves out a node's named children, as Neovim does, whose queries markdown's are (its fence content has the fence's punctuation as anonymous children). Each injection is parsed over the whole text with `includedRanges`, so its nodes are where they are in the file, and a nested injection only within its parent's ranges; a capture is cut to its layer's ranges too, so a block quote's `>` stays markdown. Injections nest four layers deep at most (markdown, inline, HTML, a script). Where captures overlap, the deeper layer wins, then the smaller node, then for one node the last pattern or the first, as the language's `pattern_precedence` in `nix/grammars.nix` says. The last is the default: tree-sitter's own highlighter, tree-sitter-highlight (which the CLI's `highlight` and `test` use), has kept the last pattern that captures a node since v0.21.0 (it kept the first before), and Neovim and Helix do the same. Some queries still put a specific pattern before the general one that would override it: go's, json's and nix's, so these three say first. Patterns are compared by their index in the query, not by the order their captures arrive in. Captures of one pattern on one node keep their written order, the first winning, so `(comment) @comment @spell` is a comment. A capture whose name starts with an underscore, such as `@_name`, is a helper for a predicate by the query language's convention, in every language: it is never drawn, so it neither colours text nor takes precedence over a real capture, and the predicates that use it still hold. A pattern with a predicate web-tree-sitter doesn't evaluate is disabled when its highlights or injections query is loaded, so it never matches: web-tree-sitter evaluates `eq?`, `match?` and `any-of?` (with their `not-` and `any-` forms) and keeps `is?`, `is-not?` and `set!` as properties, and would match a pattern with any other predicate or directive as if it held. We lose those highlights rather than draw wrong ones; `#lua-match?` isn't translated into a regular expression. The test that compiles every grammar's queries lists the disabled patterns by language and query file (cmake's and zig's `#lua-match?`, the `#offset!` of JavaScript's and TypeScript's Glimmer injection), so a grammar update that disables another fails it. A language no grammar has stays as the layer around it draws it. `injection.filename` (diff's queries), `#offset!`, `injection.self` and `injection.parent` aren't followed, so diff's injections aren't shipped.
- Languages: as many as we can. HCL and Terraform's queries are nvim-treesitter's, as tree-sitter-hcl has none. So are Haskell's, as its own are broken: an unscoped `(variable) @type` (meant to be `(type/variable) @type`) makes every variable a type where the last pattern wins, and where the first wins it hides the function and parameter captures before it; nvim-treesitter's drop it. A grammar without highlight queries of its own (dune, Common Lisp, Scheme, LaTeX, comment) waits until we take queries from elsewhere, and so does one whose queries need a predicate web-tree-sitter doesn't evaluate (Neovim's `#lua-match?`, `#has-ancestor?`, `#offset!`: Perl, Julia, Objective-C, Vue) or whose `#is?` names a local (Groovy). A `.h` file is C, not C++ or Objective-C.
- Colours are by capture name (`@function`, `@type`) in `web/src/highlight/highlight.css`, from the theme's variables (see Themes).
- Files with no grammar are shown as plain text.
- An `http://` or `https://` URL in code or in a commit's message is a link, in any language, as it is found in the text and not by the grammar. A plain click opens it in a new tab, the user's call, over cmd or ctrl and a click as in VS Code. In code it keeps the colours it has and is underlined only under the pointer. One with a placeholder in it (`https://${host}/`, `http://%s`) isn't a link. In the peek's list a line is itself a link, so its URLs aren't.
- In a markdown file, a link's destination that names a file, such as `[Building](BUILDING.md)`, is a link to that file's page at the same commit, in the same tab, as Back returns to the place. It is read as GitHub reads it: from the file's directory, or from the root after a `/`, and `#L12` names a line. A heading's fragment is kept, for the rendered page. The destinations are the grammar's `text.uri` captures, so those in code aren't links; nor are those in tables, which the grammar doesn't parse. Whether the file exists isn't checked: its page says if it doesn't.
- Later, the syntax tree can also give: the enclosing function as a hunk header, comments anchored to a function rather than lines, and diffs that ignore reformatting.

## Code navigation

Click a name in a diff or on a file's page to see where it is defined and used. This uses indexes built locally, not guesses at names with tree-sitter.

- For OCaml, `Lsp_index` asks the project's own `ocamllsp` for a file's names (semantic tokens) and each one's definition. Reading `.cmt` files is faster, but their format changes with each compiler version, and git-nit has to work with projects on any of them.
- It is in OCaml so that git-nit stays one binary. `lsp2scip`, built and installed beside it, writes the same index as a SCIP file for other tools: `lsp2scip --jobs 8 --language ml=ocaml --language mli=ocaml.interface -- ocamllsp`. It takes any language server that gives semantic tokens and UTF-8 positions, but only `ocamllsp` has been tried.
- `lsp2scip` runs one server unless `--jobs` says otherwise, the user's call: eight of a server like `rust-analyzer` would take too much memory. `ocamllsp` answers on about one core, so the command for OCaml asks for 8.
- `cmt2scip` reads the `.cmt` files instead, for projects built with the OCaml version it was. It is a command of its own, and the one `git nit index setup` suggests is still `lsp2scip`, which works with any version. It uses `merlin-lib`, the user's call: don't minimise dependencies, keep our side simple.
- `Path` is in `stdx`, not `fs`, so that its compilation unit is `Stdx__Path`: `merlin-lib` brings in `compiler-libs`, which has a `Path` too.
- `cmt2scip` prints types with full paths (`Model.Types.review`), and documentation comments as written, not as Markdown. It finds a file changed since the build by comparing it with dune's copy, and writes that as an error.
- In its SCIP file, a symbol is named by where it is defined, so it means nothing in another index.
- The project has to be built first, so the command `git nit index setup` suggests runs `dune build` before `lsp2scip`, the user's call. That includes `@ocaml-index`, with which `ocamllsp` finds references across files. `ocaml-index` isn't installed everywhere and dune fails without it, so the command adds `@ocaml-index` only if it finds it, each time it runs. If the build fails, so does indexing, and its output is in the log.
- Dune takes the outermost project for its root, so in a worktree inside another checkout, such as `.claude/worktrees/x`, `ocamllsp` finds no config for the worktree's files, and most names resolve to nothing. So that command sets `DUNE_ROOT=$(git rev-parse --show-toplevel)`, the user's idea. It doesn't where no `dune-project` is at the repository's root: it then builds each project in its own directory, and `ocamllsp` would find nothing from the root. `lsp2scip` doesn't set it itself, as it knows nothing of the language.
- `lsp2scip` writes the errors the language server publishes for a file as SCIP diagnostics, and warns of them. `ocamllsp` publishes them about 0.25 s after a file is opened, and says there are none if it is closed first, so a file is closed only once they have come. At the end it waits up to 5 s for the rest, as a server need not publish anything for a file without errors.
- An `.mli`'s declaration refers to the `.ml`'s definition, but is known only when another file uses it, and not from the ocamllsp for OCaml 4.14.
- A project says how to build its indexes with one command, in `.git-nit` at its root, which it commits. The user's call, over git-nit finding out each project's languages and toolchain. The file is in git config's syntax, as `.gitmodules` is, so git reads it:

  ```ini
  [index]
      command = nix develop -c make scip
  ```

- The command runs only once someone has allowed it, as direnv does with an `.envrc`: `git nit index allow` or `git nit index deny`. Until then `serve` warns and doesn't index. The user's call, over `serve` asking in the terminal. The answer is in the repository's own git config, which its worktrees share and a clone doesn't get, as one variable for each command, `y` or `n`. Git refuses a line break in a variable's name, so one in the command is written `\n` there, and a backslash `\\`:

  ```ini
  [nit "index-command.nix develop -c make scip"]
      approved = y
  ```

- `git nit index setup` suggests a command, by the files projects have at their root (`Cargo.toml`, `tsconfig.json`, `go.mod`, `pyproject.toml` or `setup.py`, `dune-project`, `*.sln` or `*.slnx`, `*.csproj` or `*.vbproj`, and `CMakeLists.txt`, `meson.build` or a `Makefile` above C or C++ sources) anywhere git tracks them, and prints the `git config` command that sets it. The user's calls: a one-off setup, over git-nit working the command out each time it indexes, and printing what to run, over setting it unless given `--apply`. So what runs is there to see and change, but a project added later needs setup again. One run covers the projects in directories below, except that each Go module has its own. .NET solutions are indexed in one run, which indexes a project in several of them once. Only without a solution is each .NET project indexed, in its own directory, as `scip-dotnet` restores what is there. For C and C++ the command also has the build system write the `compile_commands.json` that `scip-clang` needs, into `$SCIP_OUTDIR`. The user's call: do what we can for CMake, Meson and Make. Sources that several cover use the first of those. For Make that is a full build in the worktree each time (`bear -- make -B`), as Bear sees only the commands that run. With a `.git-nit` it fails, as that is used rather than git config, and says what command the file sets. `git nit index show` prints the command in use, where it is set and whether it may run, the user's idea.
- So changing the command needs a new answer, and changing the rest of the file doesn't. Allowing `make scip` doesn't cover what the Makefile does, which a branch can change without being asked about.
- Where there is no `.git-nit`, the command is git config's `nit.index-command`, for someone who wants an index without committing a file to the project. The user's call, over a `.git/git-nit` file: `nit.port`, the keys and the themes are in git config already, and `--global` sets a default for every repository. As the last resort, that default doesn't override a project's own command. It runs without `git nit index allow`, as a clone doesn't bring git config, so whoever uses the repository set it; `git nit index allow` and `git nit index deny` fail with `index_command_in_git_config`.
- `serve` refuses to start with a file git can't read, or an answer other than `y` or `n`, as for keys.
- `git nit index run` runs the command in the working tree and stores the result as the index of the commit checked out.
- `serve` does the same by itself for the head of each open or approved review, in the worktree that has its branch checked out, the user's call. It looks every 2 s and runs one command at a time.
- It also indexes the commit someone is viewing, the head of a diff or a file's page, whether or not it is of a review. The user's call. It goes ahead of the others, at once if no command is running. The page asks with `POST /api/commits/:oid/index`, not a `GET`, as it can run the allowed command, which another site must not. It asks again every 2 s while in sight, so a commit nobody views any more isn't waited for.
- A commit checked out nowhere isn't indexed, so neither are older patchsets, and the page says so. The user's call: a worktree of `serve`'s own could index any commit, but it is rarely needed, so there is none for now.
- A commit or worktree without a `.git-nit` uses the one in the worktree `serve` runs in, tracked or not, so a branch cut before the file was committed is still indexed. The user's call. One of its own always wins, even if it sets no command. `git nit index allow` and `git nit index run` use only their own working tree's, so the page names the worktree to answer in.
- It waits, without a warning, while the worktree has uncommitted changes, and tries again if they were made while indexing. A commit whose command failed is a warning and isn't tried again until `serve` restarts or someone asks, with the page's Retry button or `POST /api/commits/:oid/index/retry`. The user's call: retrying is manual only. An unanswered command is a warning once, and `git nit index allow` is picked up without a restart. No failure stops the web server.
- Ctrl-C in the terminal stops the command along with `serve` or `git nit index run`, as they are one process group. Killing `serve` alone leaves the command to finish, and its index isn't stored. Stopping it then too would need signal handlers and a process group of its own, which isn't worth the code. The temporary directory is left for the system to clean up.
- The command gets an empty directory in `$SCIP_OUTDIR`, and every `.scip` file it leaves there is part of the one index. The user's call, over a path in `.git-nit`: nothing is written to the worktree, and an earlier run's file can't be taken for this one's. The command can hand it to a script that knows nothing of git-nit, as git-nit's own does: `make scip OUT=$SCIP_OUTDIR`.
- An index is of one commit exactly, so files git tracks must have no changes before the command runs or after, and the commit must be the same. Untracked files don't count. If the command fails, writes no `.scip` file, or one of them can't be read, nothing is stored and the index before stays.
- What it prints goes to stderr, or from `serve` to `.git/git-nit-index.log`, which each run overwrites, so that builds don't fill its terminal.
- The page links to that log while a commit is being indexed and after it failed, at `/commits/<oid>/index/log`. The user's calls: a page of its own, over lines in the card, and a log streamed over one open response, over asking for parts by offset. The server never reads a whole log at once, but cohttp-eio doesn't wait for the browser to take what it sends (6.3.0), so it holds in memory what a slow browser hasn't read yet. The user's call: that is fine here, over writing the chunks ourselves. At the end of the file it looks for more every 0.1 s until the run ends, then ends the response. The page keeps about the last 512K characters and says when it has dropped some. There is one file, so once the command has run on another commit, or `serve` has restarted, the page says the output is gone. An open log takes one of the browser's connections to the server, of which it allows about six across tabs.
- The indexes are in SQLite, the user's call over keeping them in memory. SCIP is made for passing indexes between tools and has no way to look up a position or a symbol. They are in `.git/git-nit-index.db`, apart from the reviews, so writing one doesn't hold up a review, and it can be deleted at the cost of indexing again:

  ```
  code_indexes   commit
  documents      code_index, path, first error
  symbols        code_index, name
  symbol_docs    symbol, signature (language and text), documentation
  occurrences    document, line, start and end character, symbol, role (definition, declaration or reference)
  relationships  symbol, relation, other
  ```

- A symbol with the same name in two `.scip` files is one symbol. A SCIP `local` symbol is only within its document. A path in two files, as when two `tsconfig.json` cover it, has two documents.
- Documents for files git doesn't track, such as generated ones, are left out: there is no page to show them on.
- Lines and characters count from 1 in everything git-nit stores, prints or accepts, the user's call, as the lines of threads and links do. SCIP and the language server protocol count from 0, so the code that reads and writes those converts. In OCaml a line is a `Line.t` and a column a `Col.t`, the user's idea, which are made and read only by functions that say what they count from, so mixing the two up, or adding 1 by hand, is a type error.
- Positions are stored in UTF-16, as the web page and the language server protocol count them. An index that doesn't say how it counts, as `scip-python`'s doesn't, is taken to count in UTF-16, the user's call over refusing it. If that is wrong, only names after a character that isn't ASCII are misplaced.
- `--position-encoding` has the command line count columns in `utf-8`, `utf-16` or `utf-32`, the user's call, both where it asks and in the answer. The names are the language server protocol's. The default is UTF-16, so the JSON is the web API's, which has no such choice as the page counts in UTF-16. The files are read to convert, so a name that the index has outside its file then fails, as `name_outside_file`.
- An occurrence is a name on one line. SCIP allows one to span lines, but those are left out, the user's call: git-nit's own index has none, and finding what is at a position is then a lookup by line, rather than a read of everything before it in the file.
- That database has no migrations, the user's call: it is emptied and made again when its schema isn't the one in the code, as indexes can be. Two builds with different schemas, both used on one repository, empty each other's.
- No old index is deleted yet.
- The page asks as an editor asks a language server, the user's idea: the questions and the answers are the protocol's (`textDocument/definition` and so on), but for counting from 1, over plain GETs rather than its JSON-RPC. The commit is in the path, as an index is of one commit.
- The command line asks the same questions of the commit checked out, `git nit index definition src/io.rs:40:9`, and prints the same JSON, so that an agent can check callers and types without searching the text. It reads the database directly, so `git nit serve` needn't be running. The user's calls: a command for each question, and a position rather than a symbol's name.
- The symbol asked about is the innermost at the position. A name can be of several, such as a type and a value, and the answer covers them all.
- `definition` falls back to where the symbol is declared, if the index has no definition. In OCaml it goes to the `.ml` and `declaration` to the `.mli`. `references` are uses only, and include those of symbols SCIP says are referenced together, such as a method and the interface's method it implements.
- A path that isn't a file in the commit is a 404, `file_not_found`, the user's call, so that a mistyped path doesn't look like a name with no uses. The command line fails with the same error.
- A commit with no index is a 404, `commit_not_indexed`, which isn't an empty list: that is a position with no symbol, or one from a library. There is no falling back to another commit's index, the user's call, to keep it simple.
- A few words beside the file count, such as `Indexed`, and on a file's page, say whether the commit has an index (`GET /api/commits/:oid/index`), and if not, why and what to run, such as `git nit index allow`; pointing at them gives the details. Words rather than an icon, so that they can be read without pointing. While indexing they count the time since the command started: git-nit doesn't know how far a command is. A project with no `.git-nit` command says so too, the user's call, so that the page is never silent about why names can't be clicked. The page asks every 2 s while the state is one that `serve` may change, and never again once there is an index.
- An index whose indexer found errors in files is used, but the page says `Indexed with errors`, as a warning, with how many files have any and the first error. The user's call: such an index is missing names, and looked like a good one. The errors are the diagnostics in the SCIP files with severity `Error`, whichever indexer wrote them; the database keeps the first of each document. `git nit index run` prints them too.
- A file at a commit has a page, `/commits/:oid/files/:path`, with a line named by the fragment, `#L12`. It is where a definition outside the diff can be read, and it needs no index.
- A file's header in a diff has a `⋯` menu at its right end, as on GitHub, with "View file", which opens that page at the diff's new commit, or at its old one for a deleted file. A submodule has no menu.
- A markdown file's page shows it rendered, with a switch to its source (`?view=source`). A URL that names a line shows the source, as only that has lines. Links in it to other files go to their pages, as they do in the source; one to a directory is plain text, as directories have no page.
- A rendered file has more than a comment does. Headings have GitHub's ids, so `#install` scrolls to one. Images in the repository are drawn, read at the same commit; one from elsewhere is still a link, or its text inside a link. Raw HTML is drawn, through DOMPurify with a list of the tags and attributes allowed: no scripts, styles or anything else that loads from elsewhere, and only the renderer's own classes. Ids start with `user-content-`, so they can't be taken for the page's.
- Back returns to where a rendered file was scrolled, kept in the history entry as a page of code keeps its place.
- With the pointer on a name that has an answer, no key needed, that name and every other drawn use, definition and declaration of the same symbol get a background, as in VS Code: in the diff, on a file's page and in the peek's preview. The user's call, a background and not an underline. All of them look alike, the definition too.
- The page asks for a drawn file's names once its commit is indexed (`GET /api/commits/:oid/names/:path`), each with the numbers of its symbols, so marking them asks nothing, nor does a click anywhere else. Names that share a symbol are marked, but not those of another symbol that the references include, such as an interface's method for one that implements it.
- A symbol's number means something only within one index. So only the side of the diff the pointer is on is marked, as the other side is another commit. The answer says when the commit was indexed, and names read before it was indexed again don't match those read after, until the page is reloaded.
- The background is a CSS custom highlight, which changes no elements; a browser without them shows only the pointer.
- Resting the pointer on a name for 300 ms shows a card with its signature and documentation, as the index has them for the symbol, so a generic function shows its general type, not the type at that use. The user's call: that is good enough. Showing it on hover rather than in the peek is the user's call too, after trying it.
- The card is above the name, or below it when there is no room. The pointer can move into it, to scroll or select. Scrolling the page, a click or a key closes it.
- The signature and the documentation are separate where the indexer separates them, as `rust-analyzer` does. `scip-typescript` writes the signature as a code block in the documentation, which is shown as it is. `lsp2scip` writes what the language server shows on hover, which has both in one Markdown text.
- `lsp2scip` asks for that once per symbol, not at every use, the user's call. It takes the answer at the `.mli`'s declaration if the index has one, as that has the documentation, else at the definition, else at the first use, as `ocamllsp` says what a constructor or a field is only where it is used. An `.mli`'s declaration is known only when another file uses it, so otherwise its documentation is missing.
- Clicking a name opens a peek under its line, as VS Code's Peek Definition does: a preview of a file on the left, and on the right the name's definition, declaration, implementations and references, whichever there are, grouped by file. On the definition itself, the references come first. It replaced a floating panel by the name. The user tried it and kept it over a sidebar like GitHub's, once it was easy to close.
- The peek is a row of the diff or of the file's page, across both halves of the split view and above any threads on the line, so it covers nothing. It is always 360 px tall. There is one at a time.
- A click or the arrow keys select an entry, which changes only the preview. Enter or a double click follows it, and the preview's header links to the file's page. Clicking a name in the preview shows its results in the same peek; Backspace or a button goes back to the name before.
- While the peek has the focus, the page's own shortcuts do nothing. Escape closes it, also from the page. So does clicking its name again, or anywhere outside it that isn't a link or a control and isn't the end of selecting text.
- The line clicked stays where it is on the screen as the peek opens, changes and closes. When the peek doesn't fit below the line, the page scrolls by just enough to show it, never taking the line out of the window, and closing it scrolls back unless the page has been scrolled since. It can't stay when a peek that was open above closes and the page isn't scrolled down far enough to make up for its height.
- Cmd-click (ctrl-click off macOS) goes straight to the definition, as in VS Code. On the definition itself, or a name with several definitions or none, it opens the peek.
- Following an entry to a line the diff has, on the same side's commit, scrolls to it there and marks it for a moment, and closes the peek; the list marks those entries. Other entries go to the file's page. An entry's link is always the file's page, so cmd-click or a middle click opens that in a new tab. The user is still to try jumping within the diff, so it isn't settled.
- A line the diff leaves out counts as in it if one step of expanding (20 lines) from a hunk shows it, and the jump takes that step. One further away opens the file's page: lines are only ever expanded from a gap's edge, so reaching it could take hundreds.
- Back returns to the place jumped from. The page keeps its place in the browser's history entry, as the row at the top of the window, what is collapsed and expanded, and the peek, since the browser's own scrolling can't find a place in rows that aren't drawn yet.
- So Back opens the peek again, at the entry followed, to go on to the next one.
- In a diff, a deleted line and the left half of the split view are asked about at the commit the diff is from, by the file's old path; every other line at the commit it is to.
- A new patchset closes the peek, as its answers are of the old commit, unless it is on a deleted line the diff still has.
- The peek opens once all four answers are in, waiting up to 150 ms more for the first files' source. It reads the others as they are scrolled to.
- The page finds the character under the pointer from the browser's caret position, so names aren't elements of their own. A click that selects text, or with another modifier key, doesn't ask.
- Left out: names from libraries, and what ocamllsp gives no token for, such as the `x` in `{ x; y }` as a use of the field.

## Releases

- A tag `v*` publishes a GitHub release with binaries for macOS on arm64 and Linux on x86_64 and arm64, the user's choice of platforms. The licence is MIT, also the user's call.
- The binaries link the system's libraries: sqlite, and zstd for `cmt2scip`, as OCaml compresses `.cmt` files with it. The user's call, over static ones, which needed Alpine, a flag against a crash on x86_64 and zstd built from source. The Linux ones are built on the oldest Ubuntu GitHub has, so that they run with the most versions of glibc.
- They are built with opam alone, not Nix, so each release also tests the opam build. A pull request that changes how they are built builds them too.
- The opam build doesn't run `atdts`, as ours is patched and opam has only the original. It uses `web/src/api.ts` as committed, through dune's `--ignore-promoted-rules`: the user's call, over a fork of `atd` to pin. CI fails if a build changes a committed file.

## Prior art

- **git-appraise** (Google, archived 2023). Reviews and comments are JSON lines in git notes on commits (`refs/notes/devtools/*`); identity is git config. Taken: no setup beyond git config. Left: notes on commits, which lose track of comments when a branch is rebased; no web UI you can write in (git-appraise-web is read-only).
- **Radicle**. Patches are logs of operations in git refs, signed by a key, kept in a separate store and synced by a node. A patch has revisions (base and head commit); a code comment records the commit, path and line ranges on the old and new side (`CodeLocation`, `radicle` 0.25.1, `src/cob/common.rs:470`), stays on its revision and is never moved; a new revision lists the comments it resolves. Taken: revisions, as patchsets, both-sided line ranges, explicit resolution. Left: keys, separate storage, the node.
- **Gerrit** (from memory, not tried). Each push makes a new patch set; draft comments are published as a batch; every thread has a resolved flag; REST and SSH APIs. Taken: patch sets and their name, batched drafts, per-thread state. Left: a JVM server with its own git hosting, review per commit rather than per branch, anyone being able to resolve a thread, and no way to block until the reviewer acts.

## Future

- Stacked branches: one review across a stack.

## Open questions

- Agent kinds (chosen so they're easy to change): the kind is per name, and acting as the other kind is an error rather than changing the name's kind or recording a kind per action. There is no command yet to change a name's kind. Names in the database before the migration are taken to be people.
