import { test } from "node:test";
import assert from "node:assert/strict";
import { linesIn, scrollIntoList, scrollToShow, withAfter } from "./peek-layout.ts";

test("the page scrolls to show a peek only as far as it must, and never past its line", () => {
  assert.equal(scrollToShow(100, 500, 800), 0);
  assert.equal(scrollToShow(700, 1084, 800), 284);
  assert.equal(scrollToShow(200, 584, 300), 200);
  assert.equal(scrollToShow(-10, 374, 300), 0);
});

test("a list scrolls only for an entry that is out of it", () => {
  const list = { top: 100, bottom: 300 };
  assert.equal(scrollIntoList({ top: 100, bottom: 124 }, list), 0);
  assert.equal(scrollIntoList({ top: 90, bottom: 114 }, list), -10);
  assert.equal(scrollIntoList({ top: 290, bottom: 314 }, list), 14);
});

test("the lines drawn cover the box and stay within the file", () => {
  assert.deepEqual(linesIn({ top: 0, height: 100 }, 20, 50, 3), { first: 0, end: 8 });
  assert.deepEqual(linesIn({ top: 210, height: 100 }, 20, 50, 3), { first: 7, end: 19 });
  assert.deepEqual(linesIn({ top: 950, height: 100 }, 20, 50, 3), { first: 44, end: 50 });
  assert.deepEqual(linesIn({ top: 9000, height: 100 }, 20, 5, 3), { first: 5, end: 5 });
});

test("a row is added after another", () => {
  assert.deepEqual(withAfter([1, 2, 3], 1, 9), [1, 2, 9, 3]);
  assert.deepEqual(withAfter([1, 2], 1, 9), [1, 2, 9]);
});
