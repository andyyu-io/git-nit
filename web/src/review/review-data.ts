import { createContext, useContext } from "solid-js";
import type * as A from "../api";
import type { Viewing } from "../diff/viewed-files";
import type { Drafting } from "../threads/draft";
import { createDrafting, type Unsubmitted } from "./drafting";
import { createShown } from "./shown";
import { createViewing } from "./viewing";

/** The review a page shows, shared by its tabs. */
export type ReviewData = ReturnType<typeof createShown> & {
  review: () => A.ReviewDetail;
  /** Your draft and how to change it; absent once the review is closed. */
  drafting: () => Drafting | undefined;
  /** What was left in your draft when the review closed, if anything was. */
  unsubmitted: () => Unsubmitted | undefined;
  /** The files you have viewed, and how to tick them; absent until they are read. */
  viewing: () => Viewing | undefined;
};

export const createReviewData = (review: () => A.ReviewDetail, refresh: () => void): ReviewData => ({
  review,
  ...createShown(review),
  ...createDrafting(review, refresh),
  viewing: createViewing(review),
});

export const ReviewContext = createContext<ReviewData>();

export function useReview(): ReviewData {
  const r = useContext(ReviewContext);
  if (!r) throw new Error("useReview outside a review page");
  return r;
}
