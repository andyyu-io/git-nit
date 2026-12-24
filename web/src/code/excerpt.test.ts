import { test } from "node:test";
import assert from "node:assert/strict";
import { excerpt, markNames } from "./excerpt.ts";

test("an excerpt has no indentation, and marks the names", () => {
  assert.deepEqual(excerpt("\t  let x = x", [[0, 2, 0], [2, 6, 1], [7, 8, 2]], [{ start: 7, end: 8 }, { start: 11, end: 12 }]), {
    text: "let x = x",
    segments: [
      { text: "let ", changed: false },
      { text: "x", changed: true },
      { text: " = ", changed: false },
      { text: "x", changed: true },
    ],
    runs: [
      [0, 3, 1],
      [4, 5, 2],
    ],
  });
  const whole = excerpt("a b", [], [{ start: 2, end: Infinity }]);
  assert.deepEqual(whole.segments.map((s) => s.text), ["a ", "b"]);
});

test("an excerpt starts shortly before a name that is far along", () => {
  const text = `  ${"x".repeat(100)}name${"y".repeat(5)}`;
  const e = excerpt(text, [[2, 102, 0], [102, 106, 1]], [{ start: 102, end: 106 }]);
  assert.equal(e.text, `…${"x".repeat(24)}name${"y".repeat(5)}`);
  assert.deepEqual(e.segments.map((s) => s.text), [`…${"x".repeat(24)}`, "name", "yyyyy"]);
  assert.deepEqual(e.runs, [
    [1, 25, 0],
    [25, 29, 1],
  ]);
});

test("a line's names are marked once each, in order, to the end of the line at most", () => {
  const marks = (names: { start: number; end: number }[]) => markNames("let x = x", names);
  assert.deepEqual(marks([{ start: 8, end: 9 }, { start: 4, end: 5 }]), [
    { text: "let ", changed: false },
    { text: "x", changed: true },
    { text: " = ", changed: false },
    { text: "x", changed: true },
  ]);
  assert.deepEqual(marks([{ start: 4, end: 7 }, { start: 6, end: Infinity }]).map((s) => s.text), ["let ", "x =", " x"]);
  assert.deepEqual(marks([]), [{ text: "let x = x", changed: false }]);
});
