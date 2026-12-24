import { test } from "node:test";
import assert from "node:assert/strict";
import { placeCard } from "./hover.ts";

const window = { width: 1000, height: 800 };
const card = { width: 300, height: 100 };

test("a card goes above its name", () => {
  assert.deepEqual(placeCard({ left: 200, top: 400, bottom: 420 }, card, window), { left: 200, top: 296 });
});

test("a card goes below a name with no room above", () => {
  assert.deepEqual(placeCard({ left: 200, top: 100, bottom: 120 }, card, window), { left: 200, top: 124 });
});

test("a card stays inside the window's sides", () => {
  assert.equal(placeCard({ left: 900, top: 400, bottom: 420 }, card, window).left, 692);
  assert.equal(placeCard({ left: -50, top: 400, bottom: 420 }, card, window).left, 8);
});
