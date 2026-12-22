import { test } from "node:test";
import assert from "node:assert/strict";
import type * as A from "./api.ts";
import { settled, words } from "./index-state.ts";

const checkout: A.IndexCheckout = { worktree: "/w", command: "make scip" };

const states: Record<A.IndexState["kind"], A.IndexState> = {
  Indexed: { kind: "Indexed" },
  Indexing: { kind: "Indexing", value: checkout },
  Queued: { kind: "Queued", value: checkout },
  Uncommitted_changes: { kind: "Uncommitted_changes", value: checkout },
  Not_allowed: { kind: "Not_allowed", value: checkout },
  Denied: { kind: "Denied", value: checkout },
  Failed: { kind: "Failed", value: { problem: { message: "it broke" }, log_file: "/log" } },
  Unreadable: { kind: "Unreadable", value: { error: "git_failed", message: "bad config" } },
  Not_checked_out: { kind: "Not_checked_out", value: "feature" },
  Not_followed: { kind: "Not_followed" },
  No_command: { kind: "No_command" },
};

test("only an index is settled for good", () => {
  const forGood = Object.values(states).filter((s) => settled(s) === "for good");
  assert.deepEqual(forGood, [states.Indexed]);
});

test("a project that doesn't say how to index it has no mark, and every other state has its own words", () => {
  assert.equal(words(states.No_command), undefined);
  const sentences = Object.values(states).flatMap((s) => words(s)?.sentence ?? []);
  assert.equal(new Set(sentences).size, Object.keys(states).length - 1);
});

test("the states an answer changes give the command to run", () => {
  const runs = Object.values(states).filter((s) => words(s)?.run !== undefined);
  assert.deepEqual(runs, [states.Not_allowed, states.Denied]);
});

test("a failure says why and where the output is", () => {
  const w = words(states.Failed);
  assert.deepEqual(w!.facts, [
    { kind: "message", name: "Error", value: "it broke" },
    { kind: "code", name: "Output", value: "/log" },
  ]);
  assert.deepEqual(words(states.Unreadable)!.facts, [{ kind: "message", name: "Error", value: "bad config" }]);
});
