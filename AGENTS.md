# AGENTS.md

git-nit is a local code review tool between people and agents, in OCaml 5 with a TypeScript frontend. The design is in DESIGN.md. README.md covers the main workflows for people using git-nit: a change to one of them updates it in the same pull request.

## Build and test

- Use the nix dev shell: `nix develop` (or direnv, `.envrc` has `use flake`). Every tool comes from the flake, not the user's profile, except `ocamllsp`: `dune test` and `make scip` run the one on your `PATH`, which must be built with the flake's OCaml version.
- `dune build`, `dune test`, and `dune fmt` (ocamlformat, version pinned in `.ocamlformat`). Run all three before committing.
- `dune build` also builds the index that `ocamllsp` needs to find references across files. Add `--watch` to keep it up to date. Each worktree needs its own, and the editor there has to be started with `DUNE_ROOT` set to the worktree's path, or `ocamllsp` takes the main checkout for the root. Don't set it for `dune test`: the tests that run `ocamllsp` fail with it.
- CI (`.github/workflows/ci.yml`) runs, on each pull request, merge queue entry and push to main, `nix flake check`, `npm ci`, `dune build`, `dune build @fmt` (which fails where `dune fmt` would change something) and `dune test`, in the dev shell.
- An OCaml test that takes over 5 s fails, once it finishes. Make each with `Fixtures.case`, which checks.
- The web UI is in `web/`. Run `npm ci` there once; `dune build` then runs Vite and embeds `web/dist` in the binary, and `dune test` type-checks it and runs `web/src/**/*.test.ts` with node's test runner. `web/src/api.ts` is generated from `lib/model/api.atd` by atdts.
- Syntax highlighting grammars are in `nix/grammars.nix`. After changing it, `nix build .#grammars && cp result/grammars.lock.json web/src/`; `nix flake check` fails until the copy matches. CI uploads the files on main. The dev shell sets `GIT_NIT_GRAMMARS` to the build, which `web/src/highlight/highlighter.test.ts` highlights with.
- `nix build` (`packages.default`, also built by `nix flake check`) builds the binary and its man pages with the same dune rules, on `node_modules` installed from `web/package-lock.json` by `importNpmLock`, so there is no npm hash to update. The man pages are in the `man` output (`result-man`). `packages.cmt2scip` builds only `cmt2scip`, for other projects' dev shells.
- A new OCaml library goes in both `flake.nix` and `dune-project`, from which `dune build` writes `git_nit.opam`: releases are built with opam ([BUILDING.md](BUILDING.md)).
- To work on the UI with reloading, run `git nit serve --no-open` and then `env GIT_NIT_URL=<its url> npm run dev` in `web/`.

## Layers

- Each directory of `lib/` is a library, which can use only those its `dune` lists:
  - `stdx`: extras to the standard library, such as `List.fold` and `List.last_opt`, and to Eio (`Concurrently`, `Command`), and `Path` (a path, after Rust's `std::path`). It uses none of the others, only `eio`, and any but `scip/proto` can use it. Each `dune` opens it with `-open Stdx`, so `List` has the extras without an `open`. A new helper belongs here only if it is general and used more than once.
  - `fs`: `Fs` (the filesystem, by path, through Eio). It uses only `stdx`, and any but `stdx` and `scip/proto` can use it.
  - `model`: the domain types (`Types`, from `api.atd` and `Ids`) and every `Error`. It uses only `fs` and `stdx`.
  - `logging`: `Logging` (log sources, typed fields and output). It uses only `fs` and `stdx`, and any but those, `model` and `scip` can use it.
  - `git`: `Git` (the `git` command). It reads commits, trees and blobs from one `git cat-file --batch-command` that stays running (`Objects`), since starting git takes about 10 ms.
  - `forge`: `Forge` (the sites that host pull requests). `Provider.S` is what git-nit needs of one, and `Github` is one, through `gh`. What is particular to a forge stays in its module. It uses only `fs`, `model` and `stdx`.
  - `database`: `Db` (SQLite), `Ty` (column types), `Migrator`. It knows nothing of what is stored.
  - `storage`: `Store` (the reviews' queries, one submodule per table, each in a file of its own), `Migrations` (their schema).
  - `navigation`: `Indexing` (runs a project's index command), `Lookup` (finds a symbol's definition and uses), `Reading_order` (sorts files by which uses which), `Index_store` (the code indexes, in a database of their own). It uses `database` but not `storage`, so it knows nothing of reviews.
  - `review`: `Rules` (pure checks), `Views` (pure assembly of what callers see), the operations, each on a `Session` (a repository, its database and who acts): `Reviews`, `Review_comments`, `Drafts`, `Events`, `Repository` (git: commits, diffs and files), `Branches` (each compared with the base of its review), `Settings` (git config for the web UI) and `Indexes`; `Auto_index` (what `serve` indexes by itself, through `Indexes`); `Auto_sync` (what it reads from forges by itself, through `Pull_requests`); `Forge_publishing` (a draft, published on a pull request); `Forge_call` (time limits on what goes over the network); and what they need. `review.ml` lists the modules callers may use; it leaves out `Context` (what a `Session` holds), so callers can't reach the store.
  - `server`: `Server` (the web API and UI) and its `Listener` (the socket, and what to do when its port is taken). `Static` (the UI's files) and `Response` are for the server alone.
  - `indexer`: `Lsp_client` (a language server), `Lsp_index` (a `Code_index` from one). It doesn't use `database` or `storage`.
  - `cmt_index`: `Cmt_index` (a `Code_index` from the `.cmt` files dune leaves, read with `merlin-lib`). It uses only `fs`, `git`, `indexer`, `logging` and `stdx`.
  - `scip`: `Scip` (reads SCIP files into its own types) and, in `scip/proto`, `Scip_proto`, the format as ocaml-protoc generates it. It uses only `fs`, `model` and `stdx`; `scip/proto` uses none.
- `bin/lsp2scip` and `bin/cmt2scip` are binaries of their own, which write a repository's code index as a SCIP file, through `bin/scip_index`. They use `fs`, `git`, `indexer`, `logging`, `model`, `scip` and `stdx`, and `cmt2scip` uses `cmt_index`, so they have no SQLite or web server.
- Each directory of `web/src` imports only from `api.ts` and those before it here. A test or stylesheet sits beside what it's for; `style.css` lists the stylesheets in the order they apply.
  - `lib`: what isn't drawn, such as the API client, links, formatting and live updates.
  - `ui`: shared components, icons, keys, themes and scrolling.
  - `highlight`: syntax highlighting and its worker.
  - `code`: parsed diffs, code text, Markdown, names, the peek, the hover card and the state of the index.
  - `threads`: threads and the comment editor.
  - `diff`: a diff's files, drawn, with their tree.
  - `review`: the review page and its tabs.
  - `pages`: the other pages.
- Each layer is a module with an `.mli` that hides how it works. The CLI and the server call `Session`, the operations, `Auto_index` and `Auto_sync` only.
- What is published on a review is read through `Published.S`, which `Sources.of_review` picks: `Local` or `Mirror`. `Drafts.submit` publishes through `Local` or `Forge_publishing`. Only `Local` uses the store's threads, comments, state changes and batches.
- Rules live in `Rules` and the operations, never in `Store`. `Store` doesn't start transactions; each operation groups its writes in one.
- SQLite is reached through Caqti (`caqti-eio`, `caqti-driver-sqlite3`), which runs each statement in a system thread and keeps it prepared. Column types live in `lib/database/ty.ml`; a row is a `Ty.product` over its record, never read by column number.

## Code

- Don't identify things by strings. Ids are their own types (`Review_id.t`, `Thread_no.t`, `Oid.t`); names are for printing. Prefer a type that says what a string holds to `string`.
- A path is a `Path.t`, made where it comes in and taken apart only by `Path`'s functions. Name it `path`, not `file`: a file is what a path locates in the filesystem, and the path itself isn't one. Reach the filesystem through `Fs`, never Stdlib's `Sys`, `In_channel` or `Out_channel`, which block other fibers. The CLI prints through `Output`, on Eio's stdout.
- Match on our own variants exhaustively, without a `_` case, even when there are two, so a new variant is a compile error wherever it needs a decision.
- Use `bool` only for something with exactly two states. A bare `true` at a call site is often ambiguous: prefer a two-constructor variant or a labelled argument.
- Represent "absent" with `option` or a variant, never a sentinel (`""`, `0`, `-1`).
- Prefer typed errors to string errors: a variant that says what went wrong, keeping the source error rather than its message. Results callers branch on are variants; messages are for people. Each error's code, facts and message are built in one place (`Error.describe`), so the same mistake reads the same everywhere. Where a missing value is only an error, write `option |> Error.or_fail error`; write the match out where `Some` does more than return its value, or where `None` breaks an internal invariant.
- In a message for people, put code in backticks: commands, flags, variables, paths, settings, branches, commits and literal values. Print a value with `Code.pp` or `Code.string`, not `%S`; the page draws what is in backticks as code.
- Keep facts structured end to end, in the database, the JSON API and the events: typed fields and variants with stable codes, not prose that encodes them. Never parse display text to recover meaning.
- In `lib/review`, name a `Context.t` `cx`: `Context.read cx`. `context.ml` itself calls it `t`, and callers outside the library, who know it only as a `Session.t`, call it `session`.
- Name records rather than passing tuples of three or more; destructure tuples rather than using `fst`/`snd`.
- An internal invariant violation fails loudly (`failwith`, `invalid_arg`, `assert`). Never fall back to a default silently.
- Document a variant or field whose meaning isn't obvious from its name, in the type's definition (`(** ... *)`).
- Write multi-line strings with real newlines (`{|...|}`), not `\n` escapes.
- Build strings with `Format.asprintf` (`Format.kasprintf failwith` for failures), not `^`. Print our types with their `pp` and `%a`, not `to_string` and `%s`.
- Log through a `Logging.source`, never `print_endline`/`Printf.eprintf`: what happened as the message, in the same words each time, and what it's about as a list of `Logging.field`s: `Log.info (fun m -> m "closed the review" [ Log.review id ])`. What `fun m ->` computes runs only if the level is on. Info is for what changed, logged once it's committed; how it was done is debug. Never log what people wrote. The CLI's JSON output isn't a log.
- Always pass a trailing multi-line lambda with `@@` when it saves a level of indentation: `with_repo @@ fun dir ->`, not `with_repo (fun dir -> ...)`. The lambda takes in everything after it, so keep the parentheses where something follows the call, such as a `;`.
- Put the data first and pipe it through each step with `|>`, in the order they happen, as a Rust iterator chain reads: `heads |> List.filter is_live |> List.map view`. `Option` and `Result` chain the same way, and so does a single call with a multi-line lambda, which can stay inline. A short call on one line, `List.map view heads`, can stay as it is.
- Fold with `List.fold ~init`, not `List.fold_left`, so that the function comes last: `rows |> List.fold ~init:0 @@ fun total row -> ...`.
- Use an array for what is indexed, sliced or asked its length, and a list for what is filtered, built step by step or matched on.
- To run several things at once and name each result, use `Concurrently`'s `let+` and `and+`, not `Eio.Fiber.pair`.
- One level of abstraction per function. A function that dispatches on a variant keeps each case to a line or two and calls a helper named after the case.
- The second time some logic is written, factor it out.
- Avoid special cases: don't make one command or construct behave differently by checking its name. A special case hides a missing general mechanism; if there's no general rule, ask.

## SQL

- Timestamps are named for what happened, with `_at` (`created_at`).
- A table alias is a word, not a letter.
- Write a statement in `{|...|}`, each clause on a line of its own. A list too long for its line has one item a line.
- Don't put lists of application values (states, kinds, verdicts) in `CHECK` constraints; the OCaml types check them at the boundary, and SQLite needs a table rebuild to change a `CHECK`.
- Change the schema with a new migration in `lib/storage/migrations.ml`, with an up and a down. Never edit one that is applied anywhere but your own database: the runner refuses a migration whose checksum changed. While writing the last one, have `Session.with_open` open the store with `Mutable`, not `Frozen`, and the runner reverts and reapplies it. The code indexes have no migrations: edit `lib/navigation/index_schema.ml`, and a database with another schema is emptied and made again.
- Tables are `STRICT`. A table keyed by its parent and a number, such as `(review, n)`, is `WITHOUT ROWID`.
- Order every list by an explicit timestamp, then by id to break ties, never by insertion order alone. The event log is the exception: cursors need its sequence number.
- Make every statement with `Db.Sql.v` at the top level of its module. The query plan test checks each one, and fails on a table scan or a sort in a temporary B-tree; add the index rather than an exception.

## Tests

- Test against the real thing: real git repositories in temp directories, a real SQLite file. No stubs or mocks; a test that stubs what it's about only shows the code does what the stub assumes.
- Test through each module's public interface, so tests pin down behaviour rather than internals.
- `dune build @e2e` tests publishing on GitHub, with pull requests it opens and closes in `andyyu2004/git-nit-scratch`, or the repository `GIT_NIT_E2E_REPOSITORY` names. It needs `gh` logged in and takes a few minutes, so `dune test` and CI leave it out: run it after changing `lib/forge`, `Forge_publishing` or `Pull_requests`.
- Every feature gets tests, and so does every error: for each rule, write the ways it can be broken and check the error says so.

## Process

- Design decisions belong to the user: ask with options rather than picking one silently, and record the answer in DESIGN.md.
- Report anything that doesn't feel clean (a flag threaded through many functions, a rule that needs a second pass, a type stretched to a second meaning) and what design change might remove it, rather than working around it quietly.
- Make each change in a git worktree of its own, `.claude/worktrees/<branch>`, and keep it until the change is merged: `git nit serve` indexes a review's commit only where its branch is checked out. Pass `--root .` to dune there, or it builds the outer checkout.
- Commit as you go, one change per commit. Don't sweep unrelated files into a commit.
