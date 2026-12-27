import { test } from "node:test";
import assert from "node:assert/strict";
import type * as A from "../api.ts";
import { hasIndex, hasLog, isWaiting, settled, words } from "./index-state.ts";

const checkout: A.IndexCheckout = { worktree: "/w", command: "make scip" };

const source: A.IndexCommandSource = { source: "/serve", command: "make scip" };

const indexing: A.Indexing = { ...checkout, started_at: "2026-01-01T00:00:00Z" };

const states: Record<A.IndexState["kind"], A.IndexState> = {
  Indexed: { kind: "Indexed" },
  Indexed_with_errors: {
    kind: "Indexed_with_errors",
    value: { files: 3, files_with_errors: 2, first: { path: "a.ml", message: "Unbound module B" } },
  },
  Indexing: { kind: "Indexing", value: indexing },
  Queued: { kind: "Queued", value: checkout },
  Uncommitted_changes: { kind: "Uncommitted_changes", value: checkout },
  Not_allowed: { kind: "Not_allowed", value: source },
  Denied: { kind: "Denied", value: source },
  Failed: { kind: "Failed", value: { problem: { message: "it broke" }, log_file: "/log" } },
  Unreadable: { kind: "Unreadable", value: { error: "git_failed", message: "bad config" } },
  Not_checked_out: { kind: "Not_checked_out", value: { branch: "feature" } },
  Not_followed: { kind: "Not_followed" },
  No_command: { kind: "No_command" },
};

test("only an index is settled for good", () => {
  const forGood = Object.values(states).filter((s) => settled(s) === "for good");
  assert.deepEqual(forGood, [states.Indexed]);
});

test("every state has its own words", () => {
  for (const part of ["label", "sentence"] as const) {
    const said = Object.values(states).map((s) => words(s)[part]);
    assert.equal(new Set(said).size, said.length);
  }
});

test("without a command, the page says where to set one", () => {
  const w = words(states.No_command);
  assert.equal(w.label, "Not indexed: no index command");
  assert.equal(w.run, "git nit index setup --apply");
  assert.equal(w.sentence, "No command indexes this project. Commit a .git-nit with one or, to set one in git config, run:");
});

test("the states a command changes give it to run", () => {
  const runs = Object.values(states).filter((s) => words(s).run !== undefined);
  assert.deepEqual(runs, [states.Indexed_with_errors, states.Not_allowed, states.Denied, states.No_command]);
});

test("an index with errors can be used, but is a warning that says what is wrong", () => {
  assert.deepEqual(Object.values(states).filter(hasIndex), [states.Indexed, states.Indexed_with_errors]);
  const w = words(states.Indexed_with_errors);
  assert.equal(w.tone, "warning");
  assert.match(w.sentence, /errors in 2 of 3 files/);
  assert.deepEqual(w.facts, [
    { kind: "code", name: "File", value: "a.ml" },
    { kind: "message", name: "Error", value: "Unbound module B" },
  ]);
});

test("there is a log to read while indexing and after it failed", () => {
  assert.deepEqual(Object.values(states).filter(hasLog), [states.Indexing, states.Failed]);
});

test("a commit isn't waiting once the command has started on it", () => {
  const started = Object.values(states).filter((s) => !isWaiting(s));
  assert.deepEqual(started, [states.Indexed, states.Indexed_with_errors, states.Indexing, states.Failed]);
});

test("a failure says why and where the output is", () => {
  const w = words(states.Failed);
  assert.deepEqual(w.facts, [
    { kind: "message", name: "Error", value: "it broke" },
    { kind: "code", name: "Output", value: "/log" },
  ]);
  assert.deepEqual(words(states.Unreadable).facts, [{ kind: "message", name: "Error", value: "bad config" }]);
});

test("indexing says since when, and which command and where", () => {
  const w = words(states.Indexing);
  assert.equal(w.since, indexing.started_at);
  assert.deepEqual(w.facts.map((f) => f.name), ["Command", "Worktree"]);
});

test("a commit no branch is at may never be checked out, so it isn't asked about", () => {
  assert.equal(settled(states.Not_checked_out), "not yet");
  assert.equal(settled({ kind: "Not_checked_out", value: {} }), "until something is done");
});
