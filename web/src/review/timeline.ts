import type * as A from "../api";

/** Something on a review's Conversation tab after its description. */
export type Item =
  | { kind: "patchset"; at: A.Time; patchset: A.Patchset }
  | { kind: "batch"; at: A.Time; batch: A.Batch; started: A.Thread[] }
  | { kind: "comment"; at: A.Time; comment: A.ReviewComment }
  | { kind: "closed"; at: A.Time; closed: A.Closure };

/** What tells an item from the others of its review's timeline. */
export function itemKey(item: Item): string {
  switch (item.kind) {
    case "patchset":
      return `patchset ${item.patchset.n}`;
    case "batch":
      return `batch ${item.batch.n}`;
    case "comment":
      return `comment ${item.comment.n}`;
    case "closed":
      return "closed";
  }
}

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
    .filter(
      ({ batch, started }) =>
        batch.verdict.kind !== "Comment" || batch.dismissed || batch.comment !== undefined || started.length > 0,
    );
}

/** When a patchset happened, as the timeline orders it. git-nit first saw a pull
    request when its review was opened, which is after what was published before. */
const patchsetAt = (r: A.ReviewDetail, { n, seen_at }: A.Patchset): A.Time =>
  n === 1 && r.pull_request ? r.pull_request.created_at : seen_at;

/** A review's patchsets, batches with the threads each started, comments on
    the review published by themselves and its closing, in time order. */
export function timeline(r: A.ReviewDetail): Item[] {
  const items: Item[] = [
    ...r.patchsets.map((patchset): Item => ({ kind: "patchset", at: patchsetAt(r, patchset), patchset })),
    ...reviews(r).map((v): Item => ({ kind: "batch", at: v.batch.submitted_at, ...v })),
    ...r.comments.filter((c) => c.batch === undefined).map((comment): Item => ({ kind: "comment", at: comment.created_at, comment })),
    ...closing(r.state),
  ];
  return items.sort((a, b) => Date.parse(a.at) - Date.parse(b.at));
}
