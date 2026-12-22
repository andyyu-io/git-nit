import type * as A from "./api";
import type { Range } from "./links";
import { reviews } from "./timeline.ts";

export function revision(r: A.ReviewDetail, n: A.RevisionNo): A.Revision {
  const rev = r.revisions.find((v) => v.n === n);
  if (!rev) throw new Error(`review ${r.id} has no revision ${n}`);
  return rev;
}

/** The revision the tabs show: the latest. */
export const latestRevision = (r: A.ReviewDetail): A.Revision => revision(r, r.latest_revision);

/** A revision's own changes, from its base to its head. */
export const ownRange = (v: A.Revision): Range => ({ from: v.base, to: v.head });

/** What changed from one revision's head to another's. */
export const betweenRange = (from: A.Revision, to: A.Revision): Range => ({ from: from.head, to: to.head });

/** What a revision's push changed: from the previous revision's head, or for
    the first revision its own changes. */
export const pushedRange = (r: A.ReviewDetail, v: A.Revision): Range =>
  v.n === 1 ? ownRange(v) : betweenRange(revision(r, v.n - 1), v);

/** What a range of the Files tab is to the review's revisions. */
export type Compared =
  /** One revision's own changes, base to head. */
  | { kind: "own"; revision: A.Revision }
  /** From an older revision's head to a newer one's. */
  | { kind: "between"; from: A.Revision; to: A.Revision };

/** The last element of a list that passes a test. */
function findLast<T>(xs: readonly T[], p: (x: T) => boolean): T | undefined {
  for (let i = xs.length - 1; i >= 0; i--) if (p(xs[i]!)) return xs[i];
  return undefined;
}

/** The newest revision with this head: a branch can come back to a head it had. */
const byHead = (r: A.ReviewDetail, head: A.Oid) => findLast(r.revisions, (v) => v.head === head);

/** What a range is in the review's revisions; undefined when it is neither a
    revision's own changes nor from an older revision's head to a newer one's. */
export function compared(r: A.ReviewDetail, range: Range): Compared | undefined {
  const own = findLast(r.revisions, (v) => v.base === range.from && v.head === range.to);
  if (own) return { kind: "own", revision: own };
  const from = byHead(r, range.from);
  const to = byHead(r, range.to);
  return from && to && from.n < to.n ? { kind: "between", from, to } : undefined;
}

/** Two revisions compared head to head whose bases differ, as after a rebase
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

/** Whether a file of the diff between two revisions' heads came from their
    bases alone: neither revision's own changes (`touched` of their own diffs)
    have it on either side, so the author didn't change it. */
export const fromBase = (f: A.FileDiff, touched: ReadonlySet<string>): boolean =>
  ![f.old, f.new_].some((v) => v && touched.has(v.path));

/** What the Files tab names a comparison. */
export function label(r: A.ReviewDetail, c: Compared): string {
  switch (c.kind) {
    case "own":
      return `revision ${c.revision.n}`;
    case "between":
      return c.to.n === r.latest_revision ? `changes since revision ${c.from.n}` : `revision ${c.from.n}..${c.to.n}`;
  }
}

/** The revision the viewer's last review was submitted on, which "since your
    last review" compares the latest with; undefined when they have submitted
    none or their last was on the latest revision. Replying to a thread or
    moving it isn't a review. */
export function lastReviewed(r: A.ReviewDetail, viewer: A.Author): A.Revision | undefined {
  const last = findLast(reviews(r), (v) => v.batch.author.name === viewer.name)?.batch;
  return last && last.revision !== r.latest_revision ? revision(r, last.revision) : undefined;
}

/** An entry of the Files tab's revision picker: what it shows, and the range,
    absent for the latest revision. */
export type Choice = { label: string; range?: Range };

/** The revision picker's entries: the latest revision, since the viewer's last
    review when there is one, and since each older revision, newest first. */
export function choices(r: A.ReviewDetail, viewer: A.Author): Choice[] {
  const latest = latestRevision(r);
  const since = lastReviewed(r, viewer);
  const older = r.revisions.filter((v) => v.n < latest.n).reverse();
  return [
    { label: `Latest revision (${latest.n})` },
    ...(since ? [{ label: `Since your last review (revision ${since.n})`, range: betweenRange(since, latest) }] : []),
    ...older.map((v) => ({ label: `Changes since revision ${v.n}`, range: betweenRange(v, latest) })),
  ];
}
