import { test } from "node:test";
import assert from "node:assert/strict";
import { columns, readWrapping, wrappedRows } from "./wrap.ts";

test("lines wrap unless the browser keeps scrolling", () => {
  assert.equal(readWrapping(null), "wrap");
  assert.equal(readWrapping("wrap"), "wrap");
  assert.equal(readWrapping("scroll"), "scroll");
});

test("an unknown kept value wraps", () => {
  assert.equal(readWrapping("sideways"), "wrap");
});

test("a tab takes the line to the next tab stop", () => {
  assert.equal(columns("abc"), 3);
  assert.equal(columns("\tx"), 9);
  assert.equal(columns("ab\tx"), 9);
  assert.equal(columns("12345678\tx"), 17);
  assert.equal(columns("a\tb", 4), 5);
});

test("a character outside the BMP takes one column", () => {
  assert.equal(columns("a😀b"), 3);
});

test("a line wraps onto as many rows as its columns need", () => {
  assert.equal(wrappedRows(0, 10), 1);
  assert.equal(wrappedRows(10, 10), 1);
  assert.equal(wrappedRows(11, 10), 2);
  assert.equal(wrappedRows(31, 10), 4);
  assert.equal(wrappedRows(columns("\t\tx"), 10), 2);
});

test("a line can't wrap at no columns", () => {
  assert.throws(() => wrappedRows(1, 0), /can't wrap at 0 columns/);
});
