import { test } from "node:test";
import assert from "node:assert/strict";
import type * as A from "../api";
import { unapplied } from "./unapplied.ts";

const conflict: A.ConflictingChange = {
  entry: 1,
  thread: 3,
  wanted: { kind: "Resolved" },
  found: { kind: "Addressed" },
  conflicted_with: { name: "agent", kind: { kind: "Agent" } },
};

const failure: A.FailedChange = { entry: 2, thread: 4, wanted: { kind: "Open" }, reason: "it is locked" };

test("a submit that applied everything left nothing undone", () => {
  assert.deepEqual(unapplied({ conflicts: [], failures: [] }), []);
});

test("a conflict says who moved the thread, and a failure why and that it is still drafted", () => {
  assert.deepEqual(unapplied({ conflicts: [conflict], failures: [failure] }), [
    "Thread 3: agent moved it to addressed, so it wasn't made resolved. Its comment was posted.",
    "Thread 4 wasn't made open, and that is still in your draft: it is locked",
  ]);
});
