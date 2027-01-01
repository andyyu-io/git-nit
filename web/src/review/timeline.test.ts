import { test } from "node:test";
import assert from "node:assert/strict";
import type * as A from "../api.ts";
import { timeline } from "./timeline.ts";

const agent: A.Author = { name: "agent", kind: { kind: "Agent" } };
const you: A.Author = { name: "you", kind: { kind: "Person" } };

const snapshot = (n: number, seen_at: string): A.Snapshot => ({ n, base_branch: "main", base: "b", head: `h${n}`, seen_at });

const batch = (n: number, submitted_at: string): A.Batch => ({
  n,
  author: you,
  verdict: { kind: "Comment" },
  comment: { n, author: you, body: "Nice", batch: n, created_at: submitted_at },
  snapshot: 1,
  threads: [],
  submitted_at,
});

const review = (closed?: A.Closure): A.ReviewDetail => ({
  id: 1,
  title: "Change a",
  author: agent,
  branch: "feature",
  base: "main",
  state: closed ? { kind: "Closed", value: closed } : { kind: "Open" },
  latest_snapshot: 2,
  open_threads: 0,
  addressed_threads: 0,
  created_at: "2026-01-01T00:00:00.000000Z",
  updated_at: "2026-01-01T00:00:00.000000Z",
  body: "",
  snapshots: [snapshot(1, "2026-01-01T00:00:00.000000Z"), snapshot(2, "2026-01-03T00:00:00.000000Z")],
  batches: [batch(1, "2026-01-02T00:00:00.000000Z"), batch(2, "2026-01-05T00:00:00.000000Z")],
  comments: [],
  threads: [],
  verdicts: [],
  valid_transitions: [],
});

const kinds = (r: A.ReviewDetail) => timeline(r).map((i) => `${i.kind} ${i.at.slice(0, 10)}`);

test("an open review's timeline has no closing, nor its first snapshot", () => {
  assert.deepEqual(kinds(review()), ["batch 2026-01-02", "snapshot 2026-01-03", "batch 2026-01-05"]);
});

test("a batch of only replies or state changes isn't on the timeline", () => {
  const replied = { ...batch(3, "2026-01-06T00:00:00.000000Z"), comment: undefined };
  const r = review();
  const kept = kinds(r);
  assert.deepEqual(kinds({ ...r, batches: [...r.batches, replied] }), kept);
  const approved: A.Batch = { ...replied, verdict: { kind: "Approve" } };
  assert.deepEqual(kinds({ ...r, batches: [...r.batches, approved] }), [...kept, "batch 2026-01-06"]);
});

test("a review comment is on the timeline, in time order, unless its batch is", () => {
  const comment: A.ReviewComment = { n: 1, author: you, body: "Nice", created_at: "2026-01-04T00:00:00.000000Z" };
  const r = { ...review(), comments: [comment, { ...comment, n: 2, batch: 1 }] };
  const item = timeline(r)[2];
  assert.deepEqual(item, { kind: "comment", at: comment.created_at, comment });
  assert.equal(timeline(r).filter((i) => i.kind === "comment").length, 1);
});

test("the closing is in time order among the other items", () => {
  const closed: A.Closure = { outcome: { kind: "Merged" }, by: you, at: "2026-01-04T00:00:00.000000Z" };
  assert.deepEqual(kinds(review(closed)), [
    "batch 2026-01-02",
    "snapshot 2026-01-03",
    "closed 2026-01-04",
    "batch 2026-01-05",
  ]);
  const item = timeline(review(closed)).find((i) => i.kind === "closed");
  assert.deepEqual(item, { kind: "closed", at: closed.at, closed });
});
