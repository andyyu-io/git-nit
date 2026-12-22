import type * as A from "./api";

/** Something on a review's Conversation tab after its description. */
export type Item =
  | { kind: "revision"; at: A.Time; revision: A.Revision }
  | { kind: "batch"; at: A.Time; batch: A.Batch; started: A.Thread[] }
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
  for (const b of r.batches) for (const t of b.threads) if (!firstBatch.has(t)) firstBatch.set(t, b.n);
  return r.batches
    .map((batch) => ({ batch, started: r.threads.filter((t) => firstBatch.get(t.n) === batch.n) }))
    .filter(({ batch, started }) => batch.verdict.kind !== "Comment" || batch.body !== undefined || started.length > 0);
}

/** A review's revisions, batches with the threads each started, and its closing, in time order. */
export function timeline(r: A.ReviewDetail): Item[] {
  const items: Item[] = [
    ...r.revisions.map((revision): Item => ({ kind: "revision", at: revision.seen_at, revision })),
    ...reviews(r).map((v): Item => ({ kind: "batch", at: v.batch.submitted_at, ...v })),
    ...closing(r.state),
  ];
  return items.sort((a, b) => Date.parse(a.at) - Date.parse(b.at));
}
