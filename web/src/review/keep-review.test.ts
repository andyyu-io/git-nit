import { test } from "node:test";
import assert from "node:assert/strict";
import type * as A from "../api";
import { keepReview } from "./keep-review.ts";

const you: A.Author = { name: "you", kind: { kind: "Person" } };
const at = "2026-01-01T00:00:00.000000Z";

const comment = (id: number, body: string): A.Comment => ({ id, author: you, body, created_at: at });

const thread = (n: number, ...comments: A.Comment[]): A.Thread => ({
  review: 1,
  n,
  patchset: 1,
  commit: "h1",
  path: "a.ts",
  side: { kind: "New" },
  line_start: 1,
  line_end: 1,
  quoted: "a",
  created_by: you,
  created_at: at,
  anchor: { kind: "Current", value: { path: "a.ts", line_start: 1, line_end: 1 } },
  state: { kind: "Open" },
  valid_transitions: [{ kind: "Resolved" }],
  comments,
});

const batch = (n: number, body: string): A.Batch => ({
  n,
  author: you,
  verdict: { kind: "Comment" },
  comment: { n, author: you, body, batch: n, created_at: at },
  is_yours: true,
  dismissed: false,
  patchset: 1,
  threads: [],
  submitted_at: at,
});

/** Made anew each time, as a review read from the server is. */
const review = (over: Partial<A.ReviewDetail> = {}): A.ReviewDetail => ({
  id: 1,
  title: "Change a",
  author: you,
  branch: "feature",
  base: "main",
  state: { kind: "Open" },
  latest_patchset: 1,
  open_threads: 2,
  addressed_threads: 0,
  created_at: at,
  updated_at: at,
  body: "",
  patchsets: [{ n: 1, base: "b", head: "h1", seen_at: at }],
  batches: [batch(1, "note"), batch(2, "note")],
  threads: [thread(1, comment(1, "why?")), thread(2, comment(2, "how?"))],
  comments: [],
  verdicts: [],
  valid_transitions: [],
  ...over,
});

test("a review that didn't change keeps its patchsets, batches and threads", () => {
  const before = review();
  const after = keepReview(before, review());
  assert.equal(after.patchsets[0], before.patchsets[0]);
  after.batches.forEach((b, i) => assert.equal(b, before.batches[i]));
  after.threads.forEach((t, i) => assert.equal(t, before.threads[i]));
});

test("a reply changes its thread alone, and none of the thread's other comments", () => {
  const before = review();
  const after = keepReview(
    before,
    review({ threads: [thread(1, comment(1, "why?"), comment(3, "because")), thread(2, comment(2, "how?"))] }),
  );
  assert.notEqual(after.threads[0], before.threads[0]);
  assert.deepEqual(after.threads[0]!.comments.map((c) => c.body), ["why?", "because"]);
  assert.equal(after.threads[0]!.comments[0], before.threads[0]!.comments[0]);
  assert.equal(after.threads[1], before.threads[1]);
});

test("an item is matched by its number, not its place", () => {
  const before = review();
  const after = keepReview(
    before,
    review({
      batches: [batch(0, "earlier"), batch(1, "note"), batch(2, "edited")],
      threads: [thread(2, comment(2, "how?"))],
    }),
  );
  assert.equal(after.batches[1], before.batches[0]);
  assert.equal(after.batches[2]!.comment?.body, "edited");
  assert.deepEqual(after.threads, [before.threads[1]]);
  assert.equal(after.threads[0], before.threads[1]);
});

test("another review's threads aren't taken for this one's", () => {
  const other = review({ id: 2 });
  assert.equal(keepReview(review(), other), other);
  assert.equal(keepReview(undefined, other), other);
});
