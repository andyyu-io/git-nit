import { test } from "node:test";
import assert from "node:assert/strict";
import type * as A from "../api";
import {
  anchor,
  commitRange,
  file,
  parseAnchor,
  parseFileLine,
  parseRange,
  rangeParam,
  requestOpen,
  requestReview,
  withParam,
  type Anchor,
} from "./links.ts";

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

test("an anchor names a file or a line of it, whatever its path", () => {
  const path = "a dir/é#.ts";
  const anchors: Anchor[] = [
    { path },
    { path, line: { side: { kind: "Old" }, line: 3 } },
    { path, line: { side: { kind: "New" }, line: 12 } },
  ];
  for (const a of anchors) assert.deepEqual(parseAnchor(anchor(a), new Set([path])), a);
});

test("an anchor that is a file's whole path names the file, not a line", () => {
  assert.deepEqual(parseAnchor("#a.ts:R3", new Set(["a.ts", "a.ts:R3"])), { path: "a.ts:R3" });
});

test("an anchor to a file the diff doesn't have names nothing", () => {
  for (const hash of ["", "#b.ts", "#b.ts:R3", "#a.ts:X3"]) assert.equal(parseAnchor(hash, new Set(["a.ts"])), undefined);
});

test("a range is two commits", () => {
  const range = { from: "a", to: "b" };
  assert.deepEqual(parseRange(rangeParam(range)), range);
  for (const s of ["", "a", "a..", "..b", "a..b..c"]) assert.equal(parseRange(s), undefined);
});

test("a commit's range is from its first parent, and a root commit has none", () => {
  const commit = (parents: A.Oid[]) => ({ oid: "c", parents }) as A.Commit;
  assert.deepEqual(commitRange(commit(["a", "b"])), { from: "a", to: "c" });
  assert.equal(commitRange(commit([])), undefined);
});

test("setting a parameter keeps the others, and removing the last leaves no query", () => {
  const at = (search: string) => ({ pathname: "/p", search });
  assert.equal(withParam(at("?a=1"), "b", "2"), "/p?a=1&b=2");
  assert.equal(withParam(at("?a=1&b=2"), "b", "3"), "/p?a=1&b=3");
  assert.equal(withParam(at("?a=1&b=2"), "b", undefined), "/p?a=1");
  assert.equal(withParam(at("?b=2"), "b", undefined), "/p");
});
