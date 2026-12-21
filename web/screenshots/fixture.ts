// The repository and reviews the screenshot tests show, made with real git and the
// git-nit CLI. Every commit and every CLI call happens at a fixed time (commit dates, and
// libfaketime for git-nit), and the browser's clock is fixed at `now`, so the pages read the
// same on every run. To show something new, add a step to `steps`.
import { execFileSync } from "node:child_process";
import { mkdirSync, rmSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";

/** Where git nit serve listens while the tests run. */
export const origin = "http://127.0.0.1:7357";

/** The browser's clock. */
export const now = new Date("2026-03-02T12:00:00Z");

/** The person the server acts as. */
export const viewer = "alice";

const agent = "claude";

/** The git-nit binary dune builds. */
export const gitNit = resolve(import.meta.dirname, "../../_build/default/bin/main.exe");

type Files = Record<string, string | null>;

/** What happens in the repository, in order: a commit of some files (null deletes one) on
    the branch checked out, a branch, or a git-nit command run by someone. */
type Step =
  | { kind: "commit"; at: string; by: string; message: string; files: Files }
  | { kind: "branch"; name: string; from: string }
  | { kind: "nit"; at: string; by: string; args: string[] };

const commit = (at: string, by: string, message: string, files: Files): Step => ({ kind: "commit", at, by, message, files });
const branch = (name: string, from = "main"): Step => ({ kind: "branch", name, from });
const nit = (at: string, by: string, ...args: string[]): Step => ({ kind: "nit", at, by, args });

const queue = `(* A queue of jobs, run in the order they were added. *)

type job = { id : int; name : string; run : unit -> unit }
type t = { mutable jobs : job list }

let create () = { jobs = [] }
let push t job = t.jobs <- t.jobs @ [ job ]

let run_all t =
  List.iter (fun job -> job.run ()) t.jobs;
  t.jobs <- []
`;

const queueRetrying = `(* A queue of jobs, run in the order they were added. A job that raises
   is run again after a delay, up to [max_attempts] times. *)

type job = { id : int; name : string; run : unit -> unit }
type t = { mutable jobs : job list; max_attempts : int }

let create ?(max_attempts = 3) () = { jobs = []; max_attempts }
let push t job = t.jobs <- t.jobs @ [ job ]

let rec attempt t job n =
  match job.run () with
  | () -> Ok ()
  | exception _ when n < t.max_attempts ->
      Unix.sleepf (Backoff.delay n);
      attempt t job (n + 1)
  | exception e -> Error e

let run_all t =
  let failed = List.filter_map (fun job ->
    match attempt t job 1 with Ok () -> None | Error e -> Some (job, e)) t.jobs in
  t.jobs <- [];
  failed
`;

const backoff = `(* How long to wait before attempt [n + 1], in seconds: doubling from a
   quarter of a second, at most 30 s. *)
let delay n = Float.min 30. (0.25 *. (2. ** float_of_int (n - 1)))
`;

const options = `export type Options = {
  /** How many jobs run at once. */
  concurrency: number;
};

export function parseOptions(args: string[]): Options {
  const options: Options = { concurrency: 1 };
  for (const arg of args) {
    const [key, value] = arg.split("=");
    if (key === "--concurrency") options.concurrency = Number(value);
  }
  return options;
}
`;

const optionsRetries = `export type Options = {
  /** How many jobs run at once. */
  concurrency: number;
  /** How many times a failing job is tried. */
  maxAttempts: number;
};

export function parseOptions(args: string[]): Options {
  const options: Options = { concurrency: 1, maxAttempts: 3 };
  for (const arg of args) {
    const [key, value] = arg.split("=");
    if (key === "--concurrency") options.concurrency = Number(value);
    if (key === "--max-attempts") options.maxAttempts = Number(value);
  }
  return options;
}
`;

const optionsChecked = optionsRetries.replace(
  `    if (key === "--max-attempts") options.maxAttempts = Number(value);`,
  `    if (key === "--max-attempts") options.maxAttempts = positive(key, value);`,
) + `
function positive(key: string, value: string | undefined): number {
  const n = Number(value);
  if (!Number.isInteger(n) || n < 1) throw new Error(\`\${key} needs a whole number above 0\`);
  return n;
}
`;

const report = `#!/usr/bin/env python3
"""Prints how many jobs ran and how long they took."""

import json
import sys


def main(path: str) -> None:
    with open(path) as f:
        runs = [json.loads(line) for line in f]
    total = sum(run["seconds"] for run in runs)
    print(f"{len(runs)} jobs in {total:.1f}s")


if __name__ == "__main__":
    main(sys.argv[1])
`;

const reportRetries = report.replace(
  `    print(f"{len(runs)} jobs in {total:.1f}s")`,
  `    retried = sum(1 for run in runs if run["attempts"] > 1)
    print(f"{len(runs)} jobs in {total:.1f}s, {retried} retried")`,
);

const readme = `# runner

Runs jobs from a queue.
`;

export const steps: Step[] = [
  commit("2026-02-23T09:00:00Z", agent, "Start the job runner", {
    "README.md": readme,
    "lib/queue.ml": queue,
    "src/options.ts": options,
    "scripts/report.py": report,
  }),

  branch("parser-rewrite"),
  commit("2026-02-25T15:20:00Z", agent, "Parse options with a schema", { "src/options.ts": optionsRetries }),
  nit("2026-02-25T15:30:00Z", agent, "request", "Parse options with a schema", "--head", "parser-rewrite"),
  nit("2026-02-26T09:00:00Z", agent, "close", "1"),

  branch("readme-usage"),
  commit("2026-02-27T13:50:00Z", viewer, "Say how to run the queue", { "README.md": readme + "\nRun `dune exec runner -- jobs.json`.\n" }),
  nit("2026-02-27T14:00:00Z", viewer, "request", "Say how to run the queue", "--head", "readme-usage"),
  nit("2026-02-27T14:30:00Z", agent, "submit", "2", "--verdict", "approve", "-m", "Reads well."),

  branch("retry-jobs"),
  commit("2026-03-02T09:12:00Z", agent, "Retry a failed job with backoff", {
    "lib/queue.ml": queueRetrying,
    "lib/backoff.ml": backoff,
  }),
  commit("2026-03-02T09:40:00Z", agent, "Take the number of attempts as an option", { "src/options.ts": optionsRetries }),
  nit(
    "2026-03-02T10:00:00Z",
    agent,
    "request",
    "Retry failed jobs with backoff",
    "-m",
    "A job that raises is run again after a delay that doubles each time, up to --max-attempts times (3 by default). run_all returns the jobs that still failed.",
  ),
  nit("2026-03-02T10:20:00Z", viewer, "comment", "3", "lib/queue.ml", "14-15", "-m", "This sleeps the whole queue while one job waits. Can the delay be per job?"),
  nit("2026-03-02T10:24:00Z", viewer, "comment", "3", "src/options.ts", "13", "-m", "A typo here gives NaN attempts.", "--suggestion", '    if (key === "--max-attempts") options.maxAttempts = positive(key, value);'),
  nit("2026-03-02T10:25:00Z", viewer, "submit", "3", "--verdict", "request_changes", "-m", "Close. Two things before it goes in."),
  commit("2026-03-02T11:05:00Z", agent, "Reject a max attempts below 1, and count retries in the report", {
    "src/options.ts": optionsChecked,
    "scripts/report.py": reportRetries,
  }),
  nit("2026-03-02T11:10:00Z", agent, "addressed", "3", "2", "-m", "Checked in parseOptions now."),
  nit("2026-03-02T11:11:00Z", agent, "reply", "3", "1", "-m", "Jobs run one at a time today, so the queue waits either way. Worth changing when concurrency lands?"),
  nit("2026-03-02T11:12:00Z", agent, "submit", "3"),
];

/** faketime's form of an ISO time, read in UTC. */
export const fakeTime = (iso: string) => "@" + iso.replace("T", " ").replace(/\.\d+/, "").replace("Z", "");

const quietEnv = (by: string, at: string): NodeJS.ProcessEnv => ({
  ...process.env,
  TZ: "UTC",
  GIT_CONFIG_GLOBAL: "/dev/null",
  GIT_CONFIG_NOSYSTEM: "1",
  GIT_AUTHOR_NAME: by,
  GIT_AUTHOR_EMAIL: `${by}@example.com`,
  GIT_COMMITTER_NAME: by,
  GIT_COMMITTER_EMAIL: `${by}@example.com`,
  GIT_AUTHOR_DATE: at,
  GIT_COMMITTER_DATE: at,
  GIT_NIT_AUTHOR: by,
});

/** Runs git-nit at a time, as someone. */
export function runNit(repo: string, at: string, by: string, args: string[]): string {
  return execFileSync("faketime", ["-f", fakeTime(at), gitNit, ...args], { cwd: repo, env: quietEnv(by, at), encoding: "utf8" });
}

function git(repo: string, at: string, by: string, ...args: string[]): void {
  execFileSync("git", args, { cwd: repo, env: quietEnv(by, at), stdio: ["ignore", "ignore", "inherit"] });
}

function write(repo: string, files: Files): void {
  for (const [path, text] of Object.entries(files)) {
    const full = join(repo, path);
    if (text === null) rmSync(full);
    else {
      mkdirSync(dirname(full), { recursive: true });
      writeFileSync(full, text);
    }
  }
}

/** Makes the repository and its reviews in an empty directory. */
export function build(repo: string): void {
  git(repo, now.toISOString(), viewer, "init", "-q", "-b", "main");
  for (const step of steps) {
    switch (step.kind) {
      case "commit":
        write(repo, step.files);
        git(repo, step.at, step.by, "add", "-A");
        git(repo, step.at, step.by, "commit", "-q", "-m", step.message);
        break;
      case "branch":
        git(repo, now.toISOString(), viewer, "checkout", "-q", "-b", step.name, step.from);
        break;
      case "nit":
        runNit(repo, step.at, step.by, step.args);
        break;
    }
  }
}
