# git-nit

Review branches locally, before they become pull requests. You use a web page and agents use the command line, and either side can review the other. Reviews stay on your machine.

## Install

You need Nix. From a checkout of this repository:

```
nix profile add .
```

Or build it with dune, in the dev shell:

```
nix develop
npm --prefix web ci
dune build
dune install
```

`dune install` puts it in your opam switch. If you don't use opam, add `--prefix ~/.local`.

With `git-nit` on your `PATH`, it runs as `git nit` in any repository. There is nothing to set up: reviews are kept in the repository's `.git`, and all its worktrees share them.

## Review an agent's work

The agent names itself in its environment, once:

```
export GIT_NIT_AUTHOR=claude GIT_NIT_AGENT=1
```

Or it passes `--as claude --agent` to each command instead, as in `git nit show 1 --as claude --agent`.

1. On its branch, the agent asks for a review, which prints the review's id:

   ```
   git nit request "Retry failed uploads" -m "Three tries, then gives up."
   ```

2. You open the web page, comment on lines and submit the review:

   ```
   git nit serve
   ```

   You can also ask the agent to run it for you. The page acts as whoever started it, so the agent must leave its own name out:

   ```
   env -u GIT_NIT_AUTHOR -u GIT_NIT_AGENT git nit serve
   ```

3. The agent waits for your comments, fixes the code, commits, and says which threads it has addressed:

   ```
   git nit watch 1 --once
   git nit addressed 1 2 -m "Fixed in the last commit."
   git nit submit 1
   ```

   Here `1` is the review and `2` the thread. Commits show up in the review by themselves.

4. You look at what changed, resolve or reopen each thread, and approve.

## Have an agent review yours

1. Ask for a review from your branch's page in `git nit serve`, or with `git nit request`.
2. The agent, named as above, reads the branch, comments and submits:

   ```
   git nit show 1
   git nit comment 1 src/upload.ts 40-45 -m "This never gives up."
   git nit submit 1 --verdict request_changes
   ```

3. You reply and mark threads addressed on the page.

## Good to know

- Nobody sees what a command drafts until `git nit submit`. The other verdicts are `comment`, the default, and `approve`.
- Commands print text on a terminal and JSON anywhere else, or what you ask for with `-o text` or `-o json`. `git nit --help` lists them all.
- The base branch is `main` unless you give `--base`.
- Click a name in the code to see where it is defined and used. While `git nit serve` runs, it indexes the latest commit of each open review in the worktree that has its branch checked out, once you have run `git nit allow`. The project says how in `.git-nit`: see [Code navigation](DESIGN.md#code-navigation).
- Keys and themes are set in git config: see [Keys](DESIGN.md#keys) and [Themes](DESIGN.md#themes).

To work on git-nit itself, start with [AGENTS.md](AGENTS.md). [DESIGN.md](DESIGN.md) says why it is the way it is.
