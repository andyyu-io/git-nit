import { test } from "node:test";
import assert from "node:assert/strict";
import { file, parseFileLine } from "./links.ts";

test("a file's link escapes its path and names a line", () => {
  assert.equal(file("abc", "a dir/é#.ts"), "/commits/abc/files/a%20dir/%C3%A9%23.ts");
  assert.equal(file("abc", "a.ts", 12), "/commits/abc/files/a.ts#L12");
});

test("only a line's fragment names a line", () => {
  assert.equal(parseFileLine("#L12"), 12);
  for (const hash of ["", "#", "#L0", "#L", "#R12", "#L12x"]) assert.equal(parseFileLine(hash), undefined);
});
