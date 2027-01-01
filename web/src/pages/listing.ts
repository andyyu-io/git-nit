import * as A from "../api.ts";
import { queryOf, verdictParam, type ReviewOrder, type ReviewQuery, type VerdictFilter } from "../lib/client.ts";

/* What the lists of reviews and branches show, as their URLs say it. */

type Param = string | string[] | undefined;

/** The orders the review list offers, the default first. */
export const orders: { label: string; order: ReviewOrder }[] = [
  { label: "Newest", order: { sort: "created", direction: "desc" } },
  { label: "Oldest", order: { sort: "created", direction: "asc" } },
  { label: "Recently updated", order: { sort: "updated", direction: "desc" } },
  { label: "Least recently updated", order: { sort: "updated", direction: "asc" } },
];

const defaultOrder = orders[0]!.order;

/** Open when the URL gives no state, or none we know. */
function shownState(param: Param): A.ReviewStateKind {
  if (typeof param !== "string") return { kind: "Open" };
  try {
    return A.readReviewStateKind(param);
  } catch {
    return { kind: "Open" };
  }
}

/** Any verdict, or none, when the URL gives no filter we know. */
function shownVerdict(param: Param): VerdictFilter | undefined {
  if (typeof param !== "string") return undefined;
  if (param === "none") return { kind: "None" };
  try {
    return A.readVerdict(param);
  } catch {
    return undefined;
  }
}

function shownOrder(sort: Param, direction: Param): ReviewOrder {
  const shown = {
    sort: sort ?? defaultOrder.sort,
    direction: direction ?? defaultOrder.direction,
  };
  return (
    orders.find(({ order }) => order.sort === shown.sort && order.direction === shown.direction)?.order ?? defaultOrder
  );
}

/** Where the page starts, if it isn't the first. */
export const shownAfter = (param: Param): string | undefined => (typeof param === "string" ? param : undefined);

/** What the review list's URL asks for. */
export const shownReviews = (search: Partial<Record<string, string | string[]>>): ReviewQuery => ({
  state: shownState(search.state),
  verdict: shownVerdict(search.verdict),
  order: shownOrder(search.sort, search.direction),
  after: shownAfter(search.after),
});

/** The review list's URL for a query, without what is the default. */
export const reviewsHref = ({ state, verdict, order, after }: ReviewQuery): string =>
  `/${queryOf({
    state: state.kind === "Open" ? undefined : A.writeReviewStateKind(state),
    verdict: verdictParam(verdict),
    sort: order.sort === defaultOrder.sort ? undefined : order.sort,
    direction: order.direction === defaultOrder.direction ? undefined : order.direction,
    after,
  })}`;
