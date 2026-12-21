import { test } from "node:test";
import assert from "node:assert/strict";
import { treeRows, type TreeRow } from "./tree.ts";

const files = (...paths: string[]) => paths.map((path) => ({ path, leaf: path }));

const draw = (rows: TreeRow<string>[]) =>
  rows.map((r) => `${"  ".repeat(r.depth)}${r.kind === "dir" ? `${r.name}/` : r.name}`);

test("files nest under their directories, in the order they come", () => {
  const rows = treeRows(files("b/x.ml", "a.ml", "b/c/y.ml", "b/z.ml"), new Set());
  assert.deepEqual(draw(rows), ["b/", "  x.ml", "  c/", "    y.ml", "  z.ml", "a.ml"]);
});

test("a directory whose only child is a directory is one row", () => {
  const rows = treeRows(files(".github/actions/setup/action.yml", ".github/workflows/ci.yml"), new Set());
  assert.deepEqual(draw(rows), [".github/", "  actions/setup/", "    action.yml", "  workflows/", "    ci.yml"]);
});

test("a merged directory row has the full path", () => {
  const rows = treeRows(files("a/b/c/x.ml"), new Set());
  assert.deepEqual(rows[0], { kind: "dir", name: "a/b/c", path: "a/b/c", depth: 0 });
});

test("a collapsed directory hides what is in it", () => {
  const rows = treeRows(files("a/x.ml", "a/b/y.ml", "a/b/z.ml", "c.ml"), new Set(["a/b"]));
  assert.deepEqual(draw(rows), ["a/", "  x.ml", "  b/", "c.ml"]);
});

test("a deleted file and an added directory of the same name are both shown", () => {
  const rows = treeRows(files("a", "a/x.ml"), new Set());
  assert.deepEqual(draw(rows), ["a", "a/", "  x.ml"]);
});
