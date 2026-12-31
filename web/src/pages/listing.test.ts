import { test } from "node:test";
import assert from "node:assert/strict";
import { orders, reviewsHref, shownReviews } from "./listing.ts";

const newest = orders[0]!.order;

test("without parameters the list shows the newest open reviews", () => {
  assert.deepEqual(shownReviews({}), { state: { kind: "Open" }, order: newest, after: undefined });
  assert.equal(reviewsHref(shownReviews({})), "/");
});

test("what a URL can't mean is the default", () => {
  assert.deepEqual(shownReviews({ state: "lost", sort: "size", direction: "up" }), shownReviews({}));
});

test("every state, order and cursor survives its URL", () => {
  const after = "updated,2026-01-01T00:00:00.000000Z,7";
  for (const kind of ["Open", "Approved", "Closed"] as const)
    for (const { order } of orders) {
      const query = { state: { kind }, order, after };
      const params = new URL(reviewsHref(query), "http://localhost").searchParams;
      assert.deepEqual(shownReviews(Object.fromEntries(params)), query);
    }
});
