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

Or it passes `--as claude --agent` to each command instead, as in `git nit review show 1 --as claude --agent`.

To teach it the commands, install the skill. For Claude Code:

```
mkdir -p ~/.claude/skills/git-nit
git nit skill > ~/.claude/skills/git-nit/SKILL.md
```

Then ask it to request a review or to address yours. Print the skill again after updating git-nit.

Commands print text on a terminal and JSON anywhere else. An agent that runs them in a terminal can ask for JSON with `-o json`.

1. On its branch, the agent asks for a review, which prints the review's id:

   ```
   git nit review request "Retry failed uploads" -m "Three tries, then gives up."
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
   git nit review watch 1 --once
   git nit thread address 1 2 -m "Fixed in the last commit."
   git nit draft submit 1
   ```

   Here `1` is the review and `2` the thread. Commits show up in the review by themselves.

4. You look at what changed, resolve or reopen each thread, and approve.

## Have an agent review yours

1. In `git nit serve`, click "Request review" and choose your branch, or run `git nit review request`.
2. The agent, named as above, reads the branch, comments and submits:

   ```
   git nit review show 1
   git nit thread start 1 src/upload.ts 40-45 -m "This never gives up."
   git nit draft submit 1 --verdict request_changes
   ```

3. You reply and mark threads addressed on the page.

## Click through the code

Point at a name in a diff to highlight its uses and see its type and documentation, if the index has them. Click it to see where it is defined and used, or cmd-click (ctrl-click off macOS) to go to its definition. Order the files by "Dependencies" to read each one after those it uses. This needs an index of the code, which a command of your choice builds.

1. Set a command for the Rust, TypeScript, Go, Python, OCaml, C, C++ and .NET projects in the repository:

   ```
   git nit index setup --apply
   ```

   Without `--apply` it prints what that runs and sets nothing, so you can change it first:

   ```
   git config nit.index-command 'rust-analyzer scip . --output $SCIP_OUTDIR/rust.scip'
   ```

   Run it again when you add a project. `git nit index show` prints the command that is set, and where.

2. Leave `git nit serve` running. It indexes the latest commit of each open review, and first of all the commit you are viewing, in a worktree that has it checked out, once that has no uncommitted changes. The page says beside the file count whether it has, and if not, why. `Indexed with errors` means that the indexer found errors in some files, often as the project isn't built, so names may be missing.

Agents, and you, can ask the same index on the command line about a name in the commit checked out: `git nit index references src/upload.ts:40:9`, or `definition`, `declaration`, `implementation` or `hover`.

To share the command with everyone who works on the project, commit it in a file called `.git-nit` at the root instead:

```ini
[index]
    command = rust-analyzer scip . --output $SCIP_OUTDIR/rust.scip
```

It is used rather than the one in git config, once you let it run in your clone with `git nit index allow`. You are asked again only if the command changes. A branch without the file uses the one where `git nit serve` runs.

The command runs with `sh` at the root of the worktree. It has to write one or more [SCIP](https://github.com/sourcegraph/scip) files, named `*.scip`, to the directory in `$SCIP_OUTDIR`, and leave the files git tracks as they were. Some that work:

| Language | `command` |
| --- | --- |
| Rust | `rust-analyzer scip . --output $SCIP_OUTDIR/rust.scip` |
| TypeScript | `npx --yes @sourcegraph/scip-typescript@0.6.2 index --output $SCIP_OUTDIR/ts.scip` |
| Go | `scip-go --output $SCIP_OUTDIR/go.scip` |
| Python | `npx --yes @sourcegraph/scip-python@0.6.6 index . --project-name NAME --output $SCIP_OUTDIR/python.scip` |
| OCaml | `export DUNE_ROOT=$(git rev-parse --show-toplevel) && dune build @default $(command -v ocaml-index >/dev/null && echo @ocaml-index) && lsp2scip --jobs 8 --output $SCIP_OUTDIR/ocaml.scip --language ml=ocaml --language mli=ocaml.interface -- ocamllsp` |
| C and C++, with CMake | `cmake -S . -B $SCIP_OUTDIR/cmake.scip.build -DCMAKE_EXPORT_COMPILE_COMMANDS=ON && SDKROOT=$(xcrun --show-sdk-path 2>/dev/null) scip-clang --compdb-path=$SCIP_OUTDIR/cmake.scip.build/compile_commands.json --index-output-path=$SCIP_OUTDIR/cmake.scip` |
| C and C++, with Meson | `meson setup $SCIP_OUTDIR/meson.scip.build && SDKROOT=$(xcrun --show-sdk-path 2>/dev/null) scip-clang --compdb-path=$SCIP_OUTDIR/meson.scip.build/compile_commands.json --index-output-path=$SCIP_OUTDIR/meson.scip` |
| C and C++, with Make | `mkdir $SCIP_OUTDIR/make.scip.build && bear --output $SCIP_OUTDIR/make.scip.build/compile_commands.json -- make -B && SDKROOT=$(xcrun --show-sdk-path 2>/dev/null) scip-clang --compdb-path=$SCIP_OUTDIR/make.scip.build/compile_commands.json --index-output-path=$SCIP_OUTDIR/make.scip` |
| C# and Visual Basic | `scip-dotnet index NAME.sln --output $SCIP_OUTDIR/dotnet.scip` |

`lsp2scip` is installed with git-nit. It asks `ocamllsp`, which needs the project built, so the command does that first. If `ocaml-index` is installed, it builds `@ocaml-index` too, with which `ocamllsp` finds references across files. A project built with the same OCaml version as git-nit can use `dune build && cmt2scip --output $SCIP_OUTDIR/ocaml.scip` instead, which is much faster. For a dev shell, our flake has it alone as `packages.<system>.cmt2scip`: make our `nixpkgs` follow yours, so that both use the same OCaml. For .NET, run `dotnet tool install --global scip-dotnet`; without a solution, run it in each project's directory. For C and C++, install [`scip-clang`](https://github.com/sourcegraph/scip-clang), and [Bear](https://github.com/rizsotto/Bear) for Make. The one for Make rebuilds everything in the worktree each time. If the build generates headers, build before `scip-clang` runs. For several languages, or a build first, call a script or a make target. git-nit's own is `nix develop -c make scip OUT=$SCIP_OUTDIR`, and its [Makefile](Makefile) writes an OCaml index with `cmt2scip` and a TypeScript one.

`.git-nit` is in git config's syntax, so put a command with a `#` or `;` in it in double quotes. To try a command, run `git nit index run`, which indexes the commit checked out and shows what the command prints. Under `serve` that goes to `.git/git-nit-index.log`, which the page links to while it is indexing and if it fails. A commit that failed isn't tried again until you click Retry there or restart `git nit serve`.

## Keys and themes

Both are set in git config, for one repository or with `--global`, and read when `git nit serve` starts:

```
git config --global nit.keys.next-file ctrl+down
git config --global nit.theme.dark solarized-dark
```

Press `?` on the page for the keys. [DESIGN.md](DESIGN.md) has the rest: [keys](DESIGN.md#keys) and [themes](DESIGN.md#themes).

To work on git-nit itself, start with [AGENTS.md](AGENTS.md). [DESIGN.md](DESIGN.md) says why it is the way it is.
