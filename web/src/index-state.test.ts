import { test } from "node:test";
import assert from "node:assert/strict";
import type * as A from "./api.ts";
import { settled, words } from "./index-state.ts";

const checkout: A.IndexCheckout = { worktree: "/w", command: "make scip" };

const source: A.IndexCommandSource = { source: "/serve", command: "make scip" };

const indexing: A.Indexing = { ...checkout, started_at: "2026-01-01T00:00:00Z" };

const states: Record<A.IndexState["kind"], A.IndexState> = {
  Indexed: { kind: "Indexed" },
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

test("without a command, the page says to commit .git-nit", () => {
  const w = words(states.No_command);
  assert.equal(w.label, "Not indexed: no .git-nit command");
  assert.equal(w.sentence, "Commit a .git-nit with an index command to the branch.");
});

test("the states an answer changes give the command to run", () => {
  const runs = Object.values(states).filter((s) => words(s).run !== undefined);
  assert.deepEqual(runs, [states.Not_allowed, states.Denied]);
});

test("a failure says why and where the output is", () => {
  const w = words(states.Failed);
  assert.deepEqual(w.facts, [
    { kind: "message", name: "Error", value: "it broke" },
    { kind: "code", name: "Output", value: "/log" },
  ]);
  assert.deepEqual(words(states.Unreadable).facts, [{ kind: "message", name: "Error", value: "bad config" }]);
});

test("indexing says since when, and the last line printed once there is one", () => {
  const w = words(states.Indexing);
  assert.equal(w.since, indexing.started_at);
  assert.deepEqual(w.facts.map((f) => f.name), ["Command", "Worktree"]);
  const printed = words({ kind: "Indexing", value: { ...indexing, last_line: "12/77 files" } });
  assert.deepEqual(printed.facts.at(-1), { kind: "code", name: "Output", value: "12/77 files" });
});

test("a commit no branch is at may never be checked out, so it isn't asked about", () => {
  assert.equal(settled(states.Not_checked_out), "not yet");
  assert.equal(settled({ kind: "Not_checked_out", value: {} }), "until something is done");
});
