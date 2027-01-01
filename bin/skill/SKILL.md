---
name: git-nit
description: Local code review with git-nit (`git nit`). Use when asked to request a review of a branch, address or reply to review comments, wait for a review, review someone's branch, or merge a reviewed branch, in a repository reviewed with git-nit.
---

# git-nit

Reviews are kept in the repository's `.git`. People use a web page; you use the command line. Whoever requested a review is its author, and everyone else is a reviewer.

## Rules

- Give your name on every command, with `--as claude --agent` (your own name if you aren't Claude), unless `GIT_NIT_AUTHOR` and `GIT_NIT_AGENT=1` are already set. Without it you act as the user. Keep to one name.
- What you write is a draft that nobody sees until `git nit draft submit`.
- Output is JSON when it isn't going to a terminal. A failure exits 1 and prints an object with an `error` code and a `message`.
- Pass text with backticks, `$` or several lines on stdin, with `-F -` and a quoted heredoc, rather than `-m`.
- Don't resolve threads, approve a review or cancel one unless you were asked to.

## Find the review

```
git nit review list --state open --as claude --agent
```

Take the one whose `branch` is yours. Its `latest_verdict` is `approve` or `request_changes`, or absent if it has none yet. An approved review is still open, and takes comments. Below, `1` is the review's `id` and `2` a thread's `n`.

## Request a review

Commit first: only commits are reviewed. Then, on the branch:

```
git nit review request "Retry failed uploads" -m "Three tries, then gives up." --as claude --agent
```

Add `--base BRANCH` if it wouldn't merge into the default branch of `origin` (`main` if git doesn't know one). A branch has one open review at a time, and later commits join it by themselves.

Then, without being asked, unless the user said not to:

1. [Open the web page](#open-the-web-page) for the user, and give them the link to the review.
2. [Wait for their review](#wait-for-a-review), and address it when it comes.

To replace the title (`--title`) or description (`-m`) of a review you requested, or both, such as when later commits make them out of date:

```
git nit review edit 1 --title "Retry failed uploads slowly" -m "Three tries, a second apart, then gives up." --as claude --agent
```

To compare it with another branch, such as `main` once the branch it was stacked on is merged, give `--base`. The diff changes at once, as a new snapshot:

```
git nit review edit 1 --base main --as claude --agent
```

## Address comments

1. Read the threads:

   ```
   git nit thread list 1 --state open --as claude --agent
   ```

   `path`, `line_start` and `line_end` are where a thread was started, and `quoted` is its lines then. `anchor` says where they are now: `current` if unchanged, `modified` if edited since, or `outdated` if they were deleted or their commit is gone. A comment's `suggestion` is replacement text for the lines. Comments on the review as a whole are the `comments` of `git nit review show 1`.

2. Fix the code and commit. Commit before the next step, as it records the latest commit as the fix.

3. Mark each thread you fixed, saying what you did. Reply, without marking it, where you disagree or need an answer:

   ```
   git nit thread address 1 2 -m "Stops after three tries." --as claude --agent
   git nit thread reply 1 3 -m "The caller already checks this. Still want it here?" --as claude --agent
   ```

4. Publish them together:

   ```
   git nit draft submit 1 --as claude --agent
   ```

   A change listed in `conflicts` wasn't made, because someone else moved the thread first. Read it again.

Only the review's author can mark threads addressed. If you aren't, reply instead.

## Wait for a review

Do this after requesting a review, after addressing one and after reviewing a branch. Run it in the background, as it blocks until there is something to read:

```
git nit review watch 1 --once --filter '.kind != "resolved"' --as claude --agent
```

The filter skips threads being resolved, which need nothing from you. It prints what others have published since you last watched, one JSON object a line, for each thing they did. Its `kind` is one of:

- `comment`: `comment` is the new one, on the thread numbered `thread`, which it may have started
- `addressed` or `reopened`: the thread numbered `thread` was moved
- `review_comment`: `body` is on the review as a whole; it has no `batch` if it was published by itself
- `approved` or `changes_requested`
- `snapshot`: the branch has new commits
- `closed`: `outcome` is `merged` or `cancelled`

Lines with the same `batch` were submitted together: read them all before you start. They have only what is new. For a thread's code and what was said on it before, read the thread:

```
git nit thread show 1 2 --as claude --agent
```

Address them as above, or answer them if you are the reviewer. Then watch again, without being asked, until the review is approved or closed. Tell the user when it is.

## Close a review

Once its branch is merged, close the review as merged. Check that it was merged first, as git-nit doesn't:

```
git nit review close 1 merged --as claude --agent
```

`cancelled`, in place of `merged`, is for a review whose branch won't be merged. Use it only if you were asked to.

## Review a branch

1. Read the review. The last of its `snapshots` has the `base` and `head` to compare:

   ```
   git nit review show 1 --as claude --agent
   git diff BASE HEAD
   ```

2. Check callers and types in the code index, if there is one, rather than by searching the text. Give the position of a name, as `PATH:LINE:COL` from 1, in the commit checked out, so check out `head` first:

   ```
   git nit index references src/upload.ts:40:9 --as claude --agent
   git nit index hover src/upload.ts:40:9 --as claude --agent
   ```

   Columns count UTF-16 code units. Add `--position-encoding utf-8` to count bytes, as `rg --column` does, in the answer too.

   `definition`, `declaration` and `implementation` work the same way. `[]` means that the index knows nothing at that position; a path that isn't in the commit fails with `file_not_found`. If it fails with `commit_not_indexed`, search the text instead.

3. Comment on lines, numbered as in the file at `head`. For deleted lines, add `--side old` and number them as at `base`:

   ```
   git nit thread start 1 src/upload.ts 40-45 -m "This never gives up." --as claude --agent
   ```

   `--suggestion TEXT` proposes replacement text for the lines.

4. Check your draft, then publish it. Use `--verdict request_changes` or `--verdict approve` only if you were asked for a verdict:

   ```
   git nit draft show 1 --as claude --agent
   git nit draft submit 1 -m "One question about retries." --as claude --agent
   ```

5. [Wait for the replies](#wait-for-a-review).

## Open the web page

Run this in the background, and keep it running. The page acts as whoever starts it, so leave your name out:

```
env -u GIT_NIT_AUTHOR -u GIT_NIT_AGENT git nit serve
```

It opens the user's browser and prints the page's `url`. The review is at `/reviews/1` there. If the repository is already being served, it opens that page and exits.
