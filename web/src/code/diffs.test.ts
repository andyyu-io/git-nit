import { test } from "node:test";
import assert from "node:assert/strict";
import { createTwoFilesPatch } from "diff";
import type * as A from "../api";
import {
  canDraw,
  endingAt,
  expand,
  fileBlobs,
  gaps,
  isViewed,
  items,
  parse,
  pathOn,
  split,
  splitLines,
  stepTo,
  type Expand,
  type Expansion,
  type Hunk,
  type Item,
  type Kept,
  type Line,
  type SplitItem,
} from "./diffs.ts";

const version = (path: string): A.FileVersion => ({ path, blob: "0", mode: { kind: "Regular" } });

/** The hunks of the diff between two texts, with git's three lines of context. */
function hunks(before: string, after: string): Hunk[] {
  const patch = createTwoFilesPatch("a", "b", before, after, "", "", { context: 3 });
  const file: A.FileDiff = {
    status: { kind: "Modified" },
    old: version("f"),
    new_: version("f"),
    changes: { kind: "Text", value: patch.slice(patch.indexOf("@@")) },
  };
  const [parsed] = parse({ from_: "0", to_: "1", files: [file] });
  return parsed!.hunks;
}

const numbered = (n: number) => Array.from({ length: n }, (_, i) => `line ${i + 1}`);
const text = (lines: string[]) => lines.map((l) => `${l}\n`).join("");
const change = (lines: string[], at: number[]) => lines.map((l, i) => (at.includes(i + 1) ? `changed ${i + 1}` : l));

const before = numbered(100);
const after = change(before, [30, 70]);
const twoHunks = hunks(text(before), text(after));

/** Each row in short: a header or tail by its gap and controls, a line by its type and numbers. */
function sketch(rows: Item[]): string[] {
  return rows.map((r) => {
    switch (r.kind) {
      case "hunk":
        return `hunk ${r.gap} [${r.expand.join(" ")}]`;
      case "tail":
        return `tail ${r.gap} [${r.expand.join(" ")}]`;
      case "line":
        switch (r.line.type) {
          case "normal":
            return `  ${r.line.old} ${r.line.new_}`;
          case "del":
            return `- ${r.line.old}`;
          case "add":
            return `+ ${r.line.new_}`;
        }
    }
  });
}

const none: Expansion = new Map();

/** Presses one of a gap's controls: the last hidden part's that has it, or the one from line `from` of the gap. */
function press(e: Expansion, gap: number, how: Expand, kept: Kept[] = [], from?: number, hs = twoHunks, lines = after): Expansion {
  const row = items(hs, lines, e, kept)
    .flatMap((r) => (r.kind === "line" ? [] : [r]))
    .filter((r) => r.gap === gap && r.expand.includes(how) && (from === undefined || r.hidden.from === from))
    .at(-1);
  assert.ok(row);
  return expand(e, { gap, hidden: row.hidden, how });
}

const keep = (first: number, last = first, side: A.Side = { kind: "New" }): Kept[] => [{ side, first, last }];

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

test("the gap below the last hunk is known only with the file's lines", () => {
  assert.deepEqual(gaps(twoHunks, undefined), [
    { old: 1, new_: 1, size: 26 },
    { old: 34, new_: 34, size: 33 },
  ]);
  assert.deepEqual(gaps(twoHunks, after).at(-1), { old: 74, new_: 74, size: 27 });
});

test("hunk headers carry the controls for the gap above them, and a tail row for the end", () => {
  const rows = sketch(items(twoHunks, after, none));
  assert.deepEqual(rows.filter((r) => !r.startsWith(" ") && !r.startsWith("+") && !r.startsWith("-")), [
    "hunk 0 [up]",
    "hunk 1 [down up]",
    "tail 2 [down]",
  ]);
  assert.equal(sketch(items(twoHunks, undefined, none)).at(-1), "  73 73");
});

test("expanding down shows a step below the hunk above, then the rest in one", () => {
  const once = press(none, 1, "down");
  const rows = sketch(items(twoHunks, after, once));
  const at = rows.indexOf("hunk 1 [all]");
  assert.deepEqual(rows.slice(at - 21, at), ["  33 33", ...Array.from({ length: 20 }, (_, i) => `  ${34 + i} ${34 + i}`)]);
  const all = sketch(items(twoHunks, after, press(once, 1, "all")));
  assert.ok(!all.some((r) => r.startsWith("hunk 1")));
  assert.deepEqual(all.slice(all.indexOf("  33 33"), all.indexOf("- 70")), [
    "  33 33",
    ...Array.from({ length: 36 }, (_, i) => `  ${34 + i} ${34 + i}`),
  ]);
});

test("lines kept in a gap are drawn with context, and controls for what's hidden on each side", () => {
  const rows = sketch(items(twoHunks, after, none, keep(50, 51)));
  const from = rows.indexOf("  33 33");
  assert.deepEqual(rows.slice(from, from + 12), [
    "  33 33",
    "tail 1 [all]",
    ...Array.from({ length: 8 }, (_, i) => `  ${47 + i} ${47 + i}`),
    "hunk 1 [all]",
    "  67 67",
  ]);
});

test("lines kept beside a hunk or lines already shown join them", () => {
  const kept = (first: number, e = none) =>
    sketch(items(twoHunks, after, e, keep(first))).filter((r) => /^(tail|hunk) 1/.test(r));
  assert.deepEqual(kept(35), ["hunk 1 [down up]"]);
  assert.deepEqual(kept(65), ["hunk 1 [down up]"]);
  assert.deepEqual(kept(50, press(none, 1, "down")), ["hunk 1 [all]"]);
});

test("lines kept are found by their side, and wait for the file's lines", () => {
  const inserted = ["new", ...after];
  const hs = hunks(text(before), text(inserted));
  const kept = (lines: readonly string[] | undefined, side: A.Side, line: number) =>
    sketch(items(hs, lines, none, keep(line, line, side)));
  assert.ok(kept(inserted, { kind: "Old" }, 50).includes("  50 51"));
  assert.ok(kept(inserted, { kind: "New" }, 51).includes("  50 51"));
  assert.ok(!kept(undefined, { kind: "New" }, 51).includes("  50 51"));
  assert.deepEqual(kept(inserted, { kind: "New" }, 900), kept(inserted, { kind: "New" }, 31));
});

test("lines hidden beside kept ones expand from them as from a hunk, and stay when those go", () => {
  const lines = change(before, [5]);
  const hs = hunks(text(before), text(lines));
  const kept = keep(50);
  const controls = (e: Expansion, k: Kept[]) => sketch(items(hs, lines, e, k)).filter((r) => r.startsWith("tail"));
  const drawn = (e: Expansion, k: Kept[]) =>
    items(hs, lines, e, k).flatMap((r) => (r.kind === "line" && r.line.type === "normal" && r.line.new_ > 8 ? [r.line.new_] : []));
  const range = (from: number, to: number) => Array.from({ length: to - from + 1 }, (_, i) => from + i);
  assert.deepEqual(controls(none, kept), ["tail 1 [down up]", "tail 1 [down]"]);
  const down = press(none, 1, "down", kept, 45, hs, lines);
  assert.deepEqual(drawn(down, kept), range(47, 73));
  const both = press(down, 1, "up", kept, 0, hs, lines);
  assert.deepEqual(drawn(both, kept), range(27, 73));
  assert.deepEqual(controls(both, kept), ["tail 1 [all]", "tail 1 [down]"]);
  assert.deepEqual(drawn(both, []), [...range(27, 46), ...range(54, 73)]);
  assert.deepEqual(controls(both, []), ["tail 1 [all]", "tail 1 [all]", "tail 1 [down]"]);
});

test("a line is one step away when a step from a hunk shows it", () => {
  const [parsed] = parse({
    from_: "0",
    to_: "1",
    files: [{ status: { kind: "Modified" }, changes: { kind: "Text", value: "" } }],
  });
  const file = { ...parsed!, hunks: twoHunks };
  const to = (line: number, lines: readonly string[] | undefined = after, e = none, side: A.Side = { kind: "New" }) => {
    const step = stepTo(file, lines, e, side, line);
    return step && { gap: step.gap, how: step.how };
  };
  assert.equal(to(30), undefined);
  assert.equal(to(6), undefined);
  assert.deepEqual(to(7), { gap: 0, how: "up" });
  assert.deepEqual(to(26), { gap: 0, how: "up" });
  assert.deepEqual(to(34), { gap: 1, how: "down" });
  assert.deepEqual(to(66), { gap: 1, how: "up" });
  assert.deepEqual(to(93), { gap: 2, how: "down" });
  assert.equal(to(94), undefined);
  assert.equal(to(101), undefined);
  assert.deepEqual(to(93, undefined), { gap: 2, how: "down" });
  assert.equal(to(94, undefined), undefined);
  const once = press(none, 0, "up");
  assert.deepEqual(to(6, after, once), { gap: 0, how: "all" });
  assert.equal(to(7, after, once), undefined);
  assert.deepEqual(to(34, after, none, { kind: "Old" }), { gap: 1, how: "down" });
});

test("expanding up shows lines just above the hunk, below its header", () => {
  const rows = sketch(items(twoHunks, after, press(none, 0, "up")));
  assert.deepEqual(rows.slice(0, 3), ["hunk 0 [all]", "  7 7", "  8 8"]);
  assert.equal(rows[20], "  26 26");
  assert.equal(rows[21], "  27 27");
});

test("a gap shown whole loses its row, and a step never goes past the gap", () => {
  const e = press(press(none, 0, "up"), 0, "all");
  assert.deepEqual(sketch(items(twoHunks, after, e)).slice(0, 2), ["  1 1", "  2 2"]);
});

test("lines below an insertion keep both sides' numbers", () => {
  const inserted = [...before.slice(0, 50), "new a", "new b", ...before.slice(50)];
  const hs = hunks(text(before), text(inserted));
  const tail = gaps(hs, inserted).at(-1)!;
  assert.deepEqual(tail, { old: 54, new_: 56, size: 47 });
  const rows = sketch(items(hs, inserted, press(none, 1, "down", [], undefined, hs, inserted)));
  assert.deepEqual(rows.slice(-2), ["  73 75", "tail 1 [down]"]);
});

test("a hunk at the top of the file has a header without controls, and one at the end no tail", () => {
  const edges = change(before, [1, 100]);
  const hs = hunks(text(before), text(edges));
  const rows = sketch(items(hs, edges, none));
  assert.equal(rows[0], "hunk 0 []");
  assert.ok(!rows.some((r) => r.startsWith("tail")));
});

test("lines the diff says the file has but it doesn't are an error", () => {
  const e = press(none, 0, "up");
  assert.throws(() => items(twoHunks, after.slice(0, 10), e), /line 11 of a gap isn't in the file/);
});

/** Each split row in short: old number and new number, "." for an empty side. */
function sketchSplit(rows: SplitItem[]): string[] {
  return rows.map((r) => {
    switch (r.kind) {
      case "hunk":
      case "tail":
        return r.kind;
      case "pair":
        return `${r.old ? `${r.old.type} ${r.old.old}` : "."} | ${r.new_ ? `${r.new_.type} ${r.new_.new_}` : "."}`;
    }
  });
}

test("the split view pairs deleted lines with the added lines after them", () => {
  const old = ["a", "b", "c", "d", "e"];
  const now = ["a", "B", "C", "X", "Y", "e"];
  assert.deepEqual(sketchSplit(split(items(hunks(text(old), text(now)), now, none))), [
    "hunk",
    "normal 1 | normal 1",
    "del 2 | add 2",
    "del 3 | add 3",
    "del 4 | add 4",
    ". | add 5",
    "normal 5 | normal 6",
  ]);
});

test("the split view leaves the new side empty beside a longer run of deletions", () => {
  const old = ["a", "b", "c", "d"];
  const now = ["a", "B", "d"];
  assert.deepEqual(sketchSplit(split(items(hunks(text(old), text(now)), now, none))), [
    "hunk",
    "normal 1 | normal 1",
    "del 2 | add 2",
    "del 3 | .",
    "normal 4 | normal 3",
  ]);
});

test("the split view keeps expanded lines and the controls in place", () => {
  const rows = sketchSplit(split(items(twoHunks, after, press(none, 0, "up"))));
  assert.deepEqual(rows.slice(0, 2), ["hunk", "normal 7 | normal 7"]);
  assert.equal(rows.at(-1), "tail");
  assert.equal(rows.filter((r) => r === "del 30 | add 30").length, 1);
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
  };
  assert.equal(pathOn(f, old_), "a.ml");
  assert.equal(pathOn(f, new_), "b.ml");
  assert.equal(pathOn({ ...f, status: { kind: "Added" }, old: undefined }, old_), undefined);
});

test("a file is viewed while it has the blobs it was ticked with", () => {
  const blob = (path: string, b: A.BlobId): A.FileVersion => ({ ...version(path), blob: b });
  const f: A.FileDiff = {
    status: { kind: "Modified" },
    old: blob("a.ml", "1"),
    new_: blob("a.ml", "2"),
    changes: { kind: "Binary" },
  };
  const ticked = (path: string, blobs: A.FileBlobs) => new Map([[path, { path, blobs }]]);
  const changed = (old_blob: A.BlobId, new_blob: A.BlobId): A.FileBlobs => ({
    kind: "Changed",
    value: { old_blob, new_blob },
  });
  assert.equal(isViewed(new Map(), f), false);
  assert.equal(isViewed(ticked("a.ml", changed("1", "2")), f), true);
  assert.equal(isViewed(ticked("a.ml", changed("1", "3")), f), false);
  assert.equal(isViewed(ticked("a.ml", changed("0", "2")), f), false);
  assert.equal(isViewed(ticked("b.ml", changed("1", "2")), f), false);
  assert.equal(isViewed(ticked("a.ml", { kind: "Added", value: "2" }), f), false);
  const deleted: A.FileDiff = { ...f, status: { kind: "Deleted" }, new_: undefined };
  assert.equal(isViewed(ticked("a.ml", { kind: "Deleted", value: "1" }), deleted), true);
  assert.equal(isViewed(ticked("a.ml", changed("1", "2")), deleted), false);
  const added: A.FileDiff = { ...f, status: { kind: "Added" }, old: undefined };
  assert.equal(isViewed(ticked("a.ml", { kind: "Added", value: "2" }), added), true);
  assert.equal(isViewed(ticked("a.ml", { kind: "Deleted", value: "2" }), added), false);
});

test("a file's blobs are the sides it is on", () => {
  const f: A.FileDiff = {
    status: { kind: "Modified" },
    old: { ...version("a.ml"), blob: "1" },
    new_: { ...version("a.ml"), blob: "2" },
    changes: { kind: "Binary" },
  };
  assert.deepEqual(fileBlobs(f), { kind: "Changed", value: { old_blob: "1", new_blob: "2" } });
  assert.deepEqual(fileBlobs({ ...f, old: undefined }), { kind: "Added", value: "2" });
  assert.deepEqual(fileBlobs({ ...f, new_: undefined }), { kind: "Deleted", value: "1" });
  assert.throws(() => fileBlobs({ ...f, old: undefined, new_: undefined }));
});
