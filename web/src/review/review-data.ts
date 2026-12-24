import { createContext, useContext } from "solid-js";
import type * as A from "../api";
import type { Viewing } from "../diff/viewed-files";
import type { Drafting } from "../threads/threads";
import { createDrafting } from "./drafting";
import { createShown } from "./shown";
import { createViewing } from "./viewing";

/** The review a page shows, shared by its tabs. */
export type ReviewData = ReturnType<typeof createShown> & {
  review: () => A.ReviewDetail;
  /** Your draft and how to change it; absent once the review is closed. */
  drafting: () => Drafting | undefined;
  /** The files you have viewed, and how to tick them; absent until they are read. */
  viewing: () => Viewing | undefined;
};

export const createReviewData = (review: () => A.ReviewDetail, refresh: () => void): ReviewData => ({
  review,
  ...createShown(review),
  drafting: createDrafting(review, refresh),
  viewing: createViewing(review),
});

export const ReviewContext = createContext<ReviewData>();

export function useReview(): ReviewData {
  const r = useContext(ReviewContext);
  if (!r) throw new Error("useReview outside a review page");
  return r;
}
