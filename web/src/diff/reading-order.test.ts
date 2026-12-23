import { test } from "node:test";
import assert from "node:assert/strict";
import { placesIn } from "./reading-order.ts";

test("files are found in the order given, without those not shown", () => {
  assert.deepEqual(placesIn(["a", "b", "c"], ["c", "hidden", "a", "b"]), [2, 0, 1]);
});

test("an order that leaves a file out fails", () => {
  assert.throws(() => placesIn(["a", "b"], ["a"]), /leaves some out/);
});
