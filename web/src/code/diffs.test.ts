import { test } from "node:test";
import assert from "node:assert/strict";
import type * as A from "../api.ts";
import { canDraw, endingAt, parse, parseAfter, pathOn, splitLines, type Line } from "./diffs.ts";
import { version, hunks } from "./testing.ts";

test("splitLines drops only the newline that ends the file", () => {
  assert.deepEqual(splitLines("a\nb\n"), ["a", "b"]);
  assert.deepEqual(splitLines("a\nb"), ["a", "b"]);
  assert.deepEqual(splitLines("a\n\n"), ["a", ""]);
  assert.deepEqual(splitLines(""), []);
});

test("a hunk with an empty side starts after git's line number", () => {
  const [h] = hunks("", "a\nb\n");
  assert.deepEqual(h!.old, { start: 1, count: 0 });
  assert.deepEqual(h!.new_, { start: 1, count: 2 });
});

test("each deleted line is diffed by word with the added line it pairs with", () => {
  const [h] = hunks("x\nlet a = 1;\nlet b = 2;\ny\n", "x\nlet a = 10;\nlet b = 20;\ny\n");
  const changed = h!.lines.map((l) => (l.type === "normal" ? undefined : l.segments?.filter((s) => s.changed).map((s) => s.text)));
  assert.deepEqual(changed, [undefined, ["1"], ["2"], ["10"], ["20"], undefined]);
});

const old_: A.Side = { kind: "Old" };
const new_: A.Side = { kind: "New" };

test("a thread is drawn after the line it ends on, on its side", () => {
  const threads = [
    { n: 1, side: new_, line_end: 5 },
    { n: 2, side: old_, line_end: 5 },
    { n: 3, side: old_, line_end: 4 },
  ];
  const normal: Line = { type: "normal", old: 4, new_: 5, text: "" };
  assert.deepEqual(
    endingAt(normal, threads).map((t) => t.n),
    [1, 3],
  );
});

test("a thread on one side is not drawn after a line only on the other", () => {
  const threads = [{ side: old_, line_end: 5 }];
  assert.deepEqual(endingAt({ type: "add", new_: 5, text: "" }, threads), []);
  assert.deepEqual(endingAt({ type: "del", old: 5, text: "" }, threads), threads);
});

test("a line can be drawn in a hunk or a gap of its file, by its path on its side", () => {
  const file: A.FileDiff = {
    status: { kind: "Renamed" },
    old: version("a.ml"),
    new_: version("b.ml"),
    changes: { kind: "Text", value: "@@ -10,3 +10,4 @@\n ten\n+added\n eleven\n twelve\n" },
    generated: false,
  };
  const files = parse({ from_: "0", to_: "1", files: [file] });
  assert.equal(canDraw(files, "b.ml", new_, 13), true);
  assert.equal(canDraw(files, "b.ml", new_, 9), true);
  assert.equal(canDraw(files, "a.ml", old_, 12), true);
  assert.equal(canDraw(files, "a.ml", new_, 11), false);
  assert.equal(canDraw(files, "c.ml", new_, 11), false);
  const added = parse({ from_: "0", to_: "1", files: [{ ...file, status: { kind: "Added" }, old: undefined }] });
  assert.equal(canDraw(added, "b.ml", new_, 13), true);
  assert.equal(canDraw(added, "b.ml", new_, 14), false);
});

test("a renamed file has its old path on the old side", () => {
  const f: A.FileDiff = {
    status: { kind: "Renamed" },
    old: version("a.ml"),
    new_: version("b.ml"),
    changes: { kind: "Binary" },
    generated: false,
  };
  assert.equal(pathOn(f, old_), "a.ml");
  assert.equal(pathOn(f, new_), "b.ml");
  assert.equal(pathOn({ ...f, status: { kind: "Added" }, old: undefined }, old_), undefined);
});

test("a file that is the same in a later diff is the same object, and one that changed isn't", () => {
  const file = (path: string, value: string): A.FileDiff => ({
    status: { kind: "Modified" },
    old: version(path),
    new_: version(path),
    changes: { kind: "Text", value },
    generated: false,
  });
  const patch = "@@ -1 +1 @@\n-a\n+b\n";
  const diff = (to_: string, ...files: A.FileDiff[]): A.Diff => ({ from_: "0", to_, files });
  const first = parse(diff("1", file("a", patch), file("b", patch)));
  const next = parseAfter(first, diff("2", file("new", patch), file("a", patch), file("b", patch.replace("+b", "+c"))));
  assert.equal(next[1], first[0]);
  assert.notEqual(next[2], first[1]);
  assert.deepEqual(next.map((p) => pathOn(p.file, new_)), ["new", "a", "b"]);
});
