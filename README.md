# git-nit

Review branches on your own machine, before they become pull requests. You use a web page, agents use the command line, and either can review the other.

![A comment on a diff in git-nit](docs/images/review.png)

## Install

Download a [release](https://github.com/andyyu-io/git-nit/releases) into `~/.local`, and have `~/.local/bin` on your `PATH`:

```
mkdir -p ~/.local
curl -fL https://github.com/andyyu-io/git-nit/releases/latest/download/git-nit-macos-arm64.tar.gz | tar xz -C ~/.local --strip-components 1
```

On macOS, use `curl` rather than a browser: macOS blocks the binaries when a browser downloaded them, as Apple hasn't notarized them. To allow a copy you have, run `xattr -dr com.apple.quarantine` on its directory.

On Linux, take `git-nit-linux-x86_64.tar.gz` or `git-nit-linux-arm64.tar.gz` instead.

The binaries need:

- macOS: version 15 or later, on Apple silicon.
- Linux: glibc 2.35 or later, as in Ubuntu 22.04, and sqlite (`libsqlite3-0` on Debian and Ubuntu).
- `cmt2scip`, which indexes OCaml: zstd (`brew install zstd`, or `libzstd1`).

Or install it with Nix:

```
nix profile add github:andyyu-io/git-nit
```

To build it yourself, with Nix or [with opam alone](BUILDING.md#with-opam-without-nix), see [BUILDING.md](BUILDING.md).

It runs as `git nit` in any repository, with nothing to set up. Reviews are kept in the repository's `.git`, and all its worktrees share them.

## Review a pull request

With [`gh`](https://cli.github.com) installed and logged in:

```
git nit pr 123
git nit serve
```

The first checks the pull request out in a worktree of its own, `<repo>-worktrees/pr-123` beside your checkout, and opens a review of it. While `serve` runs, new commits and comments on GitHub show up by themselves. Comment, reply and resolve as in any review: what you submit is published on GitHub as you, by `gh`. GitHub takes comments only on lines near a change. An agent can read the review but not write on it. Only GitHub works so far.

If the project has an [index command](#click-through-the-code), `serve` runs it there, which can run the pull request's code.

## Set up your agent

Install the skill that teaches it the commands. For Claude Code:

```
mkdir -p ~/.claude/skills/git-nit
git nit skill > ~/.claude/skills/git-nit/SKILL.md
```

Do this again after updating git-nit.

## Review an agent's work

1. Tell the agent, once its work is done:

   > Request a review with git-nit.

   It opens the page in your browser and waits for you.

2. Comment on lines and submit your review.
3. The agent sees it by itself. It fixes the code, commits, marks each thread addressed and waits again. The page updates as it does.
4. Resolve or reopen each thread, and approve when you're happy.

To open the page yourself, run `git nit serve`.

![A thread that the agent has addressed](docs/images/addressed.png)

## Have an agent review yours

1. On the page, click "Request review" and choose your branch. Or, on the branch:

   ```
   git nit review request "Retry failed uploads" -m "Three tries, then gives up."
   ```

2. Ask the agent to review it. It comments, then waits for your replies.
3. Reply and mark threads addressed on the page.

## Click through the code

Click a name in a diff to see where it is defined and used. Point at it for its type and documentation.

![The definition and uses of a function, below the line it was clicked on](docs/images/peek.png)

This needs an index of the code. git-nit suggests a command to build one for Rust, TypeScript, Go, Python, OCaml, C, C++ and .NET:

```
git nit index setup          # print the command
git nit index setup --apply  # use it
```

The command uses each language's own indexer, which you may have to install. While `git nit serve` runs, it indexes each open review whose branch is checked out without uncommitted changes. The page says if it couldn't, and why.

To try the command, run `git nit index run`.

### Use your own command

Any command works if it writes [SCIP](https://github.com/sourcegraph/scip) files, named `*.scip`, to `$SCIP_OUTDIR`. It runs with `sh` at the root of the worktree, and must leave the files git tracks as they were.

```
git config nit.index-command 'rust-analyzer scip . --output $SCIP_OUTDIR/rust.scip'
```

To share it with everyone on the project, commit it in a file called `.git-nit` at the root:

```ini
[index]
    command = rust-analyzer scip . --output $SCIP_OUTDIR/rust.scip
```

Each person allows it once in their clone, with `git nit index allow`, and again if it changes.

## Commands

| Command | What it does |
| --- | --- |
| `git nit serve` | Open the web page |
| `git nit review` | Request, read, edit, watch and close reviews |
| `git nit thread` | Read threads, and draft new ones, replies and changes of state |
| `git nit draft` | Show, change and submit your draft |
| `git nit index` | Index the code, and look names up in it |
| `git nit skill` | Print the skill for agents |

Add `--help` to any of them for the details. They print text on a terminal and JSON anywhere else, or what you ask for with `-o`.

You act as `user.name` from git config. An agent gives its own name, with `--as claude --agent` or in its environment:

```
export GIT_NIT_AUTHOR=claude GIT_NIT_AGENT=1
```

## Keys and themes

Press `?` on the page for the keys. Change them, or the theme, in git config, then restart `git nit serve`:

```
git config --global nit.keys.next-file ctrl+down
git config --global nit.theme.dark solarized-dark
```

The themes are `github-light`, `github-dark`, `solarized-light` and `solarized-dark`. Set `nit.theme.light` for when your system is in light mode.

To make your own, set the colours to change, and the theme to change them in (GitHub's if you leave out `base`):

```
git config --global nit.theme.mine.base solarized-dark
git config --global nit.theme.mine.background '#1a1b26'
git config --global nit.theme.dark mine
```

The colours are listed under `theme_colours` in [api.atd](lib/model/api.atd). In the config file itself, put them in double quotes, since `#` starts a comment.

## Contributing

Start with [AGENTS.md](AGENTS.md). [DESIGN.md](DESIGN.md) says why git-nit is the way it is.

## Licence

[MIT](LICENSE)
