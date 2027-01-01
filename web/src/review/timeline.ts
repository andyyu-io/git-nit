import type * as A from "../api";

/** Something on a review's Conversation tab after its description. */
export type Item =
  | { kind: "snapshot"; at: A.Time; snapshot: A.Snapshot }
  | { kind: "batch"; at: A.Time; batch: A.Batch; started: A.Thread[] }
  | { kind: "comment"; at: A.Time; comment: A.ReviewComment }
  | { kind: "closed"; at: A.Time; closed: A.Closure };

/** The review's closing, if it is closed. */
function closing(s: A.ReviewState): Item[] {
  switch (s.kind) {
    case "Closed":
      return [{ kind: "closed", at: s.value.at, closed: s.value }];
    case "Open":
    case "Approved":
      return [];
  }
}

/** A review's batches with the threads each started. Batches of only replies
    and state changes are left out: those show in their threads. */
export function reviews(r: A.ReviewDetail): { batch: A.Batch; started: A.Thread[] }[] {
  const firstBatch = new Map<A.ThreadNo, A.BatchNo>();
  for (const b of r.batches) for (const { thread } of b.threads) if (!firstBatch.has(thread)) firstBatch.set(thread, b.n);
  return r.batches
    .map((batch) => ({ batch, started: r.threads.filter((t) => firstBatch.get(t.n) === batch.n) }))
    .filter(({ batch, started }) => batch.verdict.kind !== "Comment" || batch.comment !== undefined || started.length > 0);
}

/** A review's snapshots after the first, which the review's opening shows, batches with the threads each started, comments on the review published by themselves and its closing, in time order. */
export function timeline(r: A.ReviewDetail): Item[] {
  const items: Item[] = [
    ...r.snapshots.slice(1).map((snapshot): Item => ({ kind: "snapshot", at: snapshot.seen_at, snapshot })),
    ...reviews(r).map((v): Item => ({ kind: "batch", at: v.batch.submitted_at, ...v })),
    ...r.comments.filter((c) => c.batch === undefined).map((comment): Item => ({ kind: "comment", at: comment.created_at, comment })),
    ...closing(r.state),
  ];
  return items.sort((a, b) => Date.parse(a.at) - Date.parse(b.at));
}
