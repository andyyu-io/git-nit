import { test } from "node:test";
import assert from "node:assert/strict";
import { file, parseFileLine, requestOpen, requestReview } from "./links.ts";

test("a file's link escapes its path and names a line", () => {
  assert.equal(file("abc", "a dir/é#.ts"), "/commits/abc/files/a%20dir/%C3%A9%23.ts");
  assert.equal(file("abc", "a.ts", 12), "/commits/abc/files/a.ts#L12");
});

test("a link to request a review of a branch opens the form", () => {
  const url = new URL(requestReview("fix/a b"), "http://localhost");
  assert.equal(url.pathname, "/branches/fix/a%20b");
  assert.equal(requestOpen(url.searchParams.get("request") ?? undefined), true);
  for (const param of [undefined, "", "closed", ["open", "open"]]) assert.equal(requestOpen(param), false);
});

test("only a line's fragment names a line", () => {
  assert.equal(parseFileLine("#L12"), 12);
  for (const hash of ["", "#", "#L0", "#L", "#R12", "#L12x"]) assert.equal(parseFileLine(hash), undefined);
});
