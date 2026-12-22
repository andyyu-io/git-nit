import { test } from "node:test";
import assert from "node:assert/strict";
import { parts, type Part } from "./message.ts";

const text = (text: string): Part => ({ kind: "text", text });
const code = (text: string): Part => ({ kind: "code", text });

test("what is in backticks is code", () => {
  assert.deepEqual(parts("no branch `topic/x`"), [text("no branch "), code("topic/x")]);
  assert.deepEqual(parts("`a` and `b` have no common ancestor"), [
    code("a"),
    text(" and "),
    code("b"),
    text(" have no common ancestor"),
  ]);
});

test("a message without code is one text", () => {
  assert.deepEqual(parts("review 1 is closed"), [text("review 1 is closed")]);
  assert.deepEqual(parts(""), []);
});

test("a backtick without a pair, or a pair around nothing, stays as it is", () => {
  assert.deepEqual(parts("a ` b"), [text("a ` b")]);
  assert.deepEqual(parts("is ``, which"), [text("is ``, which")]);
});

test("HTML and markdown are text", () => {
  assert.deepEqual(parts("no **branch** `<b>x</b>`"), [text("no **branch** "), code("<b>x</b>")]);
});
