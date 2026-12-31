import type * as A from "../api";
import type { Range } from "../lib/links";
import { reviews } from "./timeline.ts";

export function snapshot(r: A.ReviewDetail, n: A.SnapshotNo): A.Snapshot {
  const found = r.snapshots.find((v) => v.n === n);
  if (!found) throw new Error(`review ${r.id} has no snapshot ${n}`);
  return found;
}

/** The snapshot the tabs show: the latest. */
export const latestSnapshot = (r: A.ReviewDetail): A.Snapshot => snapshot(r, r.latest_snapshot);

/** A snapshot's own changes, from its base to its head. */
export const ownRange = (v: A.Snapshot): Range => ({ from: v.base, to: v.head });

/** The commit that threads on one side of a snapshot quote. Undefined when the
    review hasn't the snapshot yet, as your draft can be read before it. */
export function quotedCommit(r: A.ReviewDetail, n: A.SnapshotNo, side: A.Side): A.Oid | undefined {
  const found = r.snapshots.find((v) => v.n === n);
  switch (side.kind) {
    case "Old":
      return found?.base;
    case "New":
      return found?.head;
  }
}

/** What changed from one snapshot's head to another's. */
export const betweenRange = (from: A.Snapshot, to: A.Snapshot): Range => ({ from: from.head, to: to.head });

/** What a snapshot's push changed: from the previous snapshot's head, or for
    the first snapshot its own changes. */
export const pushedRange = (r: A.ReviewDetail, v: A.Snapshot): Range =>
  v.n === 1 ? ownRange(v) : betweenRange(snapshot(r, v.n - 1), v);

/** The review's base branch, changed from one to another between two snapshots. */
export interface BaseChange {
  from: string;
  to: string;
}

/** What made a snapshot after the first: a push, which may come with a new
    base branch, or a new base branch alone. */
export type SnapshotChange = { kind: "pushed"; base: BaseChange | undefined } | { kind: "rebased"; base: BaseChange };

export function snapshotChange(r: A.ReviewDetail, v: A.Snapshot): SnapshotChange {
  if (v.n === 1) throw new Error(`snapshot 1 of review ${r.id} is its request, not a change`);
  const before = snapshot(r, v.n - 1);
  const base = before.base_branch === v.base_branch ? undefined : { from: before.base_branch, to: v.base_branch };
  if (before.head !== v.head) return { kind: "pushed", base };
  if (base) return { kind: "rebased", base };
  throw new Error(`snapshot ${v.n} of review ${r.id} has the head and base branch of the one before`);
}

/** Says which snapshots were pushed after one, up to the latest. */
export const pushed = (since: A.SnapshotNo, latest: A.SnapshotNo): string =>
  latest === since + 1 ? `Snapshot ${latest} was pushed` : `Snapshots ${since + 1} to ${latest} were pushed`;

/** What a range of the Files tab is to the review's snapshots. */
export type Compared =
  /** One snapshot's own changes, base to head. */
  | { kind: "own"; snapshot: A.Snapshot }
  /** From an older snapshot's head to a newer one's. */
  | { kind: "between"; from: A.Snapshot; to: A.Snapshot };

/** The last element of a list that passes a test. */
function findLast<T>(xs: readonly T[], p: (x: T) => boolean): T | undefined {
  for (let i = xs.length - 1; i >= 0; i--) if (p(xs[i]!)) return xs[i];
  return undefined;
}

/** The newest snapshot with this head: a branch can come back to a head it had. */
const byHead = (r: A.ReviewDetail, head: A.Oid) => findLast(r.snapshots, (v) => v.head === head);

/** What a range is in the review's snapshots; undefined when it is neither a
    snapshot's own changes nor from an older snapshot's head to a newer one's. */
export function compared(r: A.ReviewDetail, range: Range): Compared | undefined {
  const own = findLast(r.snapshots, (v) => v.base === range.from && v.head === range.to);
  if (own) return { kind: "own", snapshot: own };
  const from = byHead(r, range.from);
  const to = byHead(r, range.to);
  return from && to && from.n < to.n ? { kind: "between", from, to } : undefined;
}

/** Two snapshots compared head to head whose bases differ, as after a rebase
    onto a newer base; undefined for any other comparison. */
export function movedBase(c: Compared | undefined): Extract<Compared, { kind: "between" }> | undefined {
  switch (c?.kind) {
    case "between":
      return c.from.base === c.to.base ? undefined : c;
    case "own":
    case undefined:
      return undefined;
  }
}

/** The paths of the files some diffs change, on either side. */
export function touched(diffs: readonly A.Diff[]): Set<string> {
  const paths = new Set<string>();
  for (const d of diffs) for (const f of d.files) for (const v of [f.old, f.new_]) if (v) paths.add(v.path);
  return paths;
}

/** Whether a file of the diff between two snapshots' heads came from their
    bases alone: neither snapshot's own changes (`touched` of their own diffs)
    have it on either side, so the author didn't change it. */
export const fromBase = (f: A.FileDiff, touched: ReadonlySet<string>): boolean =>
  ![f.old, f.new_].some((v) => v && touched.has(v.path));

/** What the Files tab names a comparison. */
export function label(r: A.ReviewDetail, c: Compared): string {
  switch (c.kind) {
    case "own":
      return `snapshot ${c.snapshot.n}`;
    case "between":
      return c.to.n === r.latest_snapshot ? `changes since snapshot ${c.from.n}` : `snapshot ${c.from.n}..${c.to.n}`;
  }
}

/** The snapshot the viewer's last review was submitted on, which "since your
    last review" compares the latest with; undefined when they have submitted
    none or their last was on the latest snapshot. Replying to a thread,
    moving it or commenting on the review as a whole isn't a review. */
export function lastReviewed(r: A.ReviewDetail, viewer: A.Author): A.Snapshot | undefined {
  const last = findLast(reviews(r), (v) => v.batch.author.name === viewer.name)?.batch;
  return last && last.snapshot !== r.latest_snapshot ? snapshot(r, last.snapshot) : undefined;
}

/** An entry of the Files tab's snapshot picker: what it shows, and the range,
    absent for the latest snapshot. */
export type Choice = { label: string; range?: Range };

/** The snapshot picker's entries: the latest snapshot, since the viewer's last
    review when there is one, and since each older snapshot, newest first. */
export function choices(r: A.ReviewDetail, viewer: A.Author): Choice[] {
  const latest = latestSnapshot(r);
  const since = lastReviewed(r, viewer);
  const older = r.snapshots.filter((v) => v.n < latest.n).reverse();
  return [
    { label: `Latest snapshot (${latest.n})` },
    ...(since ? [{ label: `Since your last review (snapshot ${since.n})`, range: betweenRange(since, latest) }] : []),
    ...older.map((v) => ({ label: `Changes since snapshot ${v.n}`, range: betweenRange(v, latest) })),
  ];
}
