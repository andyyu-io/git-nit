import { createMemo, createResource, type Resource } from "solid-js";
import { useParams } from "@solidjs/router";
import type * as A from "../api";
import * as client from "../lib/client";
import { parseAfter, type ParsedFile } from "../code/diffs";
import { memo } from "../lib/memo";
import * as links from "../lib/links";
import { compared, latestPatchset, movedBase, ownRange, touched } from "./patchsets";

/** A diff and its files as read for display. */
export type Shown = { diff: Resource<A.Diff>; files: () => ParsedFile[] | undefined };

/** Two patchsets compared head to head across a moved base, and the paths
    their own diffs change, absent until read. */
export type Rebased = { from: A.Patchset; to: A.Patchset; touched: () => ReadonlySet<string> | undefined };

function ends(r: string): links.Range {
  const range = links.parseRange(r);
  if (!range) throw new Error(`not a range: ${r}`);
  return range;
}

/** A diff between two commits never changes. */
const readDiff = memo(links.rangeParam, ({ from, to }) => client.diff(from, to));

/** A review, once its latest patchset's diff is read too, so that a push
    changes the page once: threads are on the lines of the latest. */
export async function readWithDiff(id: A.ReviewId): Promise<A.ReviewDetail> {
  const review = await client.review(id);
  /** The Files tab reads it too, and shows why it can't. */
  await readDiff(ownRange(latestPatchset(review))).catch(() => undefined);
  return review;
}

function diffOf(range: () => string | undefined): Shown {
  const [diff] = createResource(range, (r) => readDiff(ends(r)));
  const files = createMemo((before: ParsedFile[] | undefined) => {
    const d = diff.latest;
    return d && parseAfter(before ?? [], d);
  });
  return { diff, files };
}

/** The range in the Files tab's URL, if it shows one rather than the latest patchset. */
export function useShownRange(): () => links.Range | undefined {
  const params = useParams();
  return () => (params.range === undefined ? undefined : links.parseRange(params.range));
}

/** The code of a review's latest patchset, and of the range in the URL when there is one. */
export function createShown(review: () => A.ReviewDetail) {
  const params = useParams();
  const inUrl = useShownRange();
  const range = createMemo(() => links.rangeParam(ownRange(latestPatchset(review()))));
  const [commits] = createResource(range, (r) => client.commits(ends(r).from, ends(r).to));
  const latest = diffOf(range);
  const picked = diffOf(() => params.range);
  const shownLatest = () => params.range === undefined || params.range === range();
  const moved = createMemo(
    () => {
      const r = inUrl();
      return movedBase(r && compared(review(), r));
    },
    undefined,
    { equals: (a, b) => a?.from.n === b?.from.n && a?.to.n === b?.to.n },
  );
  const [owns] = createResource(moved, async ({ from, to }) =>
    touched(await Promise.all([from, to].map((v) => client.diff(v.base, v.head)))),
  );
  return {
    /** The latest patchset's commits. */
    commits,
    /** The latest patchset's files. */
    files: latest.files,
    /** What the Files tab shows: the range in its URL, or else the latest patchset. */
    shown: () => (shownLatest() ? latest : picked),
    /** Whether the Files tab shows the latest patchset, where threads are drawn and started. */
    shownLatest,
    /** When the Files tab compares two patchsets whose bases differ. */
    rebased: (): Rebased | undefined => {
      const m = moved();
      return m && { from: m.from, to: m.to, touched: () => owns.latest };
    },
  };
}
