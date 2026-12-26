import { test } from "node:test";
import assert from "node:assert/strict";
import type * as A from "../api";
import { isCollapsed, toggleCollapsed } from "./collapsed-threads.ts";

const author: A.Author = { kind: { kind: "Person" }, name: "ann" };

const thread = (n: number, state: A.ThreadState["kind"], review = 1): A.Thread => ({
  review,
  n,
  patchset: 1,
  commit: "h1",
  path: "a.ts",
  side: { kind: "New" },
  line_start: 1,
  line_end: 1,
  quoted: "a",
  created_by: author,
  created_at: "2026-01-01T00:00:00Z",
  anchor: { kind: "Outdated" },
  state: { kind: state },
  valid_transitions: [],
  comments: [],
});

test("only a resolved thread starts collapsed", () => {
  assert.equal(isCollapsed(thread(1, "Open")), false);
  assert.equal(isCollapsed(thread(2, "Addressed")), false);
  assert.equal(isCollapsed(thread(3, "Resolved")), true);
});

test("a toggled thread stays so when it is read again, and others don't change", () => {
  toggleCollapsed(thread(4, "Open"));
  assert.equal(isCollapsed(thread(4, "Open")), true);
  assert.equal(isCollapsed(thread(5, "Open")), false);
  assert.equal(isCollapsed(thread(4, "Open", 2)), false);
  toggleCollapsed(thread(4, "Open"));
  assert.equal(isCollapsed(thread(4, "Open")), false);
});

test("a thread expanded, reopened and resolved again is collapsed", () => {
  toggleCollapsed(thread(6, "Resolved"));
  assert.equal(isCollapsed(thread(6, "Resolved")), false);
  assert.equal(isCollapsed(thread(6, "Open")), false);
  assert.equal(isCollapsed(thread(6, "Resolved")), true);
});
