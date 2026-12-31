import type * as A from "../api";
import { keepItems } from "../lib/keep-items.ts";

const keepThread = (before: A.Thread, after: A.Thread): A.Thread => ({
  ...after,
  comments: keepItems(before.comments, after.comments, (c) => c.id),
});

/** A review read again, with the patchsets, batches, threads and comments that
    didn't change since `before` the same objects. */
export function keepReview(before: A.ReviewDetail | undefined, after: A.ReviewDetail): A.ReviewDetail {
  if (before?.id !== after.id) return after;
  return {
    ...after,
    patchsets: keepItems(before.patchsets, after.patchsets, (v) => v.n),
    batches: keepItems(before.batches, after.batches, (b) => b.n),
    comments: keepItems(before.comments, after.comments, (c) => c.n),
    threads: keepItems(before.threads, after.threads, (t) => t.n, keepThread),
  };
}
