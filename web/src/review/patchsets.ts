import type * as A from "../api";
import type { Range } from "../lib/links";
import { reviews } from "./timeline.ts";

export function patchset(r: A.ReviewDetail, n: A.PatchsetNo): A.Patchset {
  const found = r.patchsets.find((v) => v.n === n);
  if (!found) throw new Error(`review ${r.id} has no patchset ${n}`);
  return found;
}

/** The patchset the tabs show: the latest. */
export const latestPatchset = (r: A.ReviewDetail): A.Patchset => patchset(r, r.latest_patchset);

/** A patchset's own changes, from its base to its head. */
export const ownRange = (v: A.Patchset): Range => ({ from: v.base, to: v.head });

/** The commit that threads on one side of a patchset quote. Undefined when the
    review hasn't the patchset yet, as your draft can be read before it. */
export function quotedCommit(r: A.ReviewDetail, n: A.PatchsetNo, side: A.Side): A.Oid | undefined {
  const found = r.patchsets.find((v) => v.n === n);
  switch (side.kind) {
    case "Old":
      return found?.base;
    case "New":
      return found?.head;
  }
}

/** What changed from one patchset's head to another's. */
export const betweenRange = (from: A.Patchset, to: A.Patchset): Range => ({ from: from.head, to: to.head });

/** What a patchset's push changed: from the previous patchset's head, or for
    the first patchset its own changes. */
export const pushedRange = (r: A.ReviewDetail, v: A.Patchset): Range =>
  v.n === 1 ? ownRange(v) : betweenRange(patchset(r, v.n - 1), v);

/** The review's base branch, changed from one to another between two patchsets. */
export interface BaseChange {
  from: string;
  to: string;
}

/** What made a patchset: the review's request, a push, which may come with a
    new base branch, or a new base branch alone. */
export type PatchsetChange =
  | { kind: "started" }
  | { kind: "pushed"; base: BaseChange | undefined }
  | { kind: "rebased"; base: BaseChange };

export function patchsetChange(r: A.ReviewDetail, v: A.Patchset): PatchsetChange {
  if (v.n === 1) return { kind: "started" };
  const before = patchset(r, v.n - 1);
  const base = before.base_branch === v.base_branch ? undefined : { from: before.base_branch, to: v.base_branch };
  if (before.head !== v.head) return { kind: "pushed", base };
  if (base) return { kind: "rebased", base };
  throw new Error(`patchset ${v.n} of review ${r.id} has the head and base branch of the one before`);
}

/** Says which patchsets were pushed after one, up to the latest. */
export const pushed = (since: A.PatchsetNo, latest: A.PatchsetNo): string =>
  latest === since + 1 ? `Patchset ${latest} was pushed` : `Patchsets ${since + 1} to ${latest} were pushed`;

/** What a range of the Files tab is to the review's patchsets. */
export type Compared =
  /** One patchset's own changes, base to head. */
  | { kind: "own"; patchset: A.Patchset }
  /** From an older patchset's head to a newer one's. */
  | { kind: "between"; from: A.Patchset; to: A.Patchset };

/** The last element of a list that passes a test. */
function findLast<T>(xs: readonly T[], p: (x: T) => boolean): T | undefined {
  for (let i = xs.length - 1; i >= 0; i--) if (p(xs[i]!)) return xs[i];
  return undefined;
}

/** The newest patchset with this head: a branch can come back to a head it had. */
const byHead = (r: A.ReviewDetail, head: A.Oid) => findLast(r.patchsets, (v) => v.head === head);

/** What a range is in the review's patchsets; undefined when it is neither a
    patchset's own changes nor from an older patchset's head to a newer one's. */
export function compared(r: A.ReviewDetail, range: Range): Compared | undefined {
  const own = findLast(r.patchsets, (v) => v.base === range.from && v.head === range.to);
  if (own) return { kind: "own", patchset: own };
  const from = byHead(r, range.from);
  const to = byHead(r, range.to);
  return from && to && from.n < to.n ? { kind: "between", from, to } : undefined;
}

/** Two patchsets compared head to head whose bases differ, as after a rebase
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

/** Whether a file of the diff between two patchsets' heads came from their
    bases alone: neither patchset's own changes (`touched` of their own diffs)
    have it on either side, so the author didn't change it. */
export const fromBase = (f: A.FileDiff, touched: ReadonlySet<string>): boolean =>
  ![f.old, f.new_].some((v) => v && touched.has(v.path));

/** What the Files tab names a comparison. */
export function label(r: A.ReviewDetail, c: Compared): string {
  switch (c.kind) {
    case "own":
      return `patchset ${c.patchset.n}`;
    case "between":
      return c.to.n === r.latest_patchset ? `changes since patchset ${c.from.n}` : `patchset ${c.from.n}..${c.to.n}`;
  }
}

/** The patchset the viewer's last review was submitted on, which "since your
    last review" compares the latest with; undefined when they have submitted
    none or their last was on the latest patchset. Replying to a thread,
    moving it or commenting on the review as a whole isn't a review. */
export function lastReviewed(r: A.ReviewDetail, viewer: A.Author): A.Patchset | undefined {
  const last = findLast(reviews(r), (v) => v.batch.author.name === viewer.name)?.batch;
  return last && last.patchset !== r.latest_patchset ? patchset(r, last.patchset) : undefined;
}

/** An entry of the Files tab's patchset picker: what it shows, and the range,
    absent for the latest patchset. */
export type Choice = { label: string; range?: Range };

/** The patchset picker's entries: the latest patchset, since the viewer's last
    review when there is one, and since each older patchset, newest first. */
export function choices(r: A.ReviewDetail, viewer: A.Author): Choice[] {
  const latest = latestPatchset(r);
  const since = lastReviewed(r, viewer);
  const older = r.patchsets.filter((v) => v.n < latest.n).reverse();
  return [
    { label: `Latest patchset (${latest.n})` },
    ...(since ? [{ label: `Since your last review (patchset ${since.n})`, range: betweenRange(since, latest) }] : []),
    ...older.map((v) => ({ label: `Changes since patchset ${v.n}`, range: betweenRange(v, latest) })),
  ];
}
