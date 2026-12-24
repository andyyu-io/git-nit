import { test } from "node:test";
import assert from "node:assert/strict";
import type * as A from "../api";
import { currentLines, isInDiff } from "./anchors.ts";

const value: A.CurrentLines = { path: "a.ts", line_start: 3, line_end: 4 };
const current: A.Anchor = { kind: "Current", value };
const modified: A.Anchor = { kind: "Modified", value };
const outdated: A.Anchor = { kind: "Outdated" };

const inDiff = (anchor: A.Anchor, state: A.ThreadState["kind"]) => isInDiff({ anchor, state: { kind: state } });

test("a thread has lines now unless it is outdated", () => {
  assert.deepEqual(currentLines({ anchor: current }), value);
  assert.deepEqual(currentLines({ anchor: modified }), value);
  assert.equal(currentLines({ anchor: outdated }), undefined);
});

test("a thread on modified lines is in the diff until it is resolved", () => {
  assert.equal(inDiff(modified, "Open"), true);
  assert.equal(inDiff(modified, "Addressed"), true);
  assert.equal(inDiff(modified, "Resolved"), false);
});

test("a resolved thread on unchanged lines is in the diff, and an outdated one never is", () => {
  assert.equal(inDiff(current, "Resolved"), true);
  assert.equal(inDiff(outdated, "Open"), false);
});
