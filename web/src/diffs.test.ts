import { test } from "node:test";
import assert from "node:assert/strict";
import { createTwoFilesPatch } from "diff";
import type * as A from "./api";
import {
  expand,
  expandTo,
  gapAt,
  gaps,
  items,
  parse,
  split,
  splitLines,
  type Expansion,
  type Hunk,
  type Item,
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
  const [, middle] = gaps(twoHunks, after);
  const once = expand(none, 1, middle!, "down");
  const rows = sketch(items(twoHunks, after, once));
  const at = rows.indexOf("hunk 1 [all]");
  assert.deepEqual(rows.slice(at - 21, at), ["  33 33", ...Array.from({ length: 20 }, (_, i) => `  ${34 + i} ${34 + i}`)]);
  const all = sketch(items(twoHunks, after, expand(once, 1, middle!, "all")));
  assert.ok(!all.some((r) => r.startsWith("hunk 1")));
  assert.deepEqual(all.slice(all.indexOf("  33 33"), all.indexOf("- 70")), [
    "  33 33",
    ...Array.from({ length: 36 }, (_, i) => `  ${34 + i} ${34 + i}`),
  ]);
});

test("expanding up shows lines just above the hunk, below its header", () => {
  const [first] = gaps(twoHunks, after);
  const rows = sketch(items(twoHunks, after, expand(none, 0, first!, "up")));
  assert.deepEqual(rows.slice(0, 3), ["hunk 0 [all]", "  7 7", "  8 8"]);
  assert.equal(rows[20], "  26 26");
  assert.equal(rows[21], "  27 27");
});

test("a gap shown whole loses its row, and a step never goes past the gap", () => {
  const [first] = gaps(twoHunks, after);
  const e = expand(expand(expand(none, 0, first!, "up"), 0, first!, "up"), 0, first!, "down");
  assert.deepEqual(e.get(0), { top: 0, bottom: 26 });
  assert.deepEqual(sketch(items(twoHunks, after, e)).slice(0, 2), ["  1 1", "  2 2"]);
});

test("lines below an insertion keep both sides' numbers", () => {
  const inserted = [...before.slice(0, 50), "new a", "new b", ...before.slice(50)];
  const hs = hunks(text(before), text(inserted));
  const tail = gaps(hs, inserted).at(-1)!;
  assert.deepEqual(tail, { old: 54, new_: 56, size: 47 });
  const rows = sketch(items(hs, inserted, expand(none, 1, tail, "down")));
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
  const [first] = gaps(twoHunks, after);
  assert.throws(() => items(twoHunks, after.slice(0, 10), expand(none, 0, first!, "up")), /line 11 of a gap isn't in the file/);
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
  const [first] = gaps(twoHunks, after);
  const rows = sketchSplit(split(items(twoHunks, after, expand(none, 0, first!, "up"))));
  assert.deepEqual(rows.slice(0, 2), ["hunk", "normal 7 | normal 7"]);
  assert.equal(rows.at(-1), "tail");
  assert.equal(rows.filter((r) => r === "del 30 | add 30").length, 1);
});

test("each deleted line is diffed by word with the added line it pairs with", () => {
  const [h] = hunks("x\nlet a = 1;\nlet b = 2;\ny\n", "x\nlet a = 10;\nlet b = 20;\ny\n");
  const changed = h!.lines.map((l) => (l.type === "normal" ? undefined : l.segments?.filter((s) => s.changed).map((s) => s.text)));
  assert.deepEqual(changed, [undefined, ["1"], ["2"], ["10"], ["20"], undefined]);
});

test("a line is found in the gap that holds it, on either side", () => {
  const before = numbered(100);
  const after = [...before.slice(0, 29), "new", ...before.slice(29)];
  const hs = hunks(text(before), text(after));
  const gs = gaps(hs, after);
  assert.deepEqual(gapAt(gs, { kind: "New" }, 5), { index: 0, offset: 4 });
  assert.deepEqual(gapAt(gs, { kind: "Old" }, 60), { index: 1, offset: 60 - gs[1]!.old });
  assert.deepEqual(gapAt(gs, { kind: "New" }, 61), { index: 1, offset: 61 - gs[1]!.new_ });
  assert.equal(gapAt(gs, { kind: "New" }, 30), undefined);
});

test("revealing a gap's line shows it from the nearer end, with lines past it", () => {
  const g = { old: 1, new_: 1, size: 50 };
  const none: Expansion = new Map();
  assert.deepEqual(expandTo(none, 1, g, 4).get(1), { top: 8, bottom: 0 });
  assert.deepEqual(expandTo(none, 1, g, 45).get(1), { top: 0, bottom: 8 });
  assert.deepEqual(expandTo(none, 1, g, 49).get(1), { top: 0, bottom: 4 });
  assert.deepEqual(expandTo(none, 1, g, 0).get(1), { top: 4, bottom: 0 });
});

test("revealing a line next to what's shown never shows more than the gap", () => {
  const g = { old: 1, new_: 1, size: 10 };
  const e: Expansion = new Map([[0, { top: 0, bottom: 4 }]]);
  assert.deepEqual(expandTo(e, 0, g, 1).get(0), { top: 5, bottom: 4 });
  assert.deepEqual(expandTo(e, 0, g, 2).get(0), { top: 6, bottom: 4 });
  assert.deepEqual(expandTo(e, 0, g, 4).get(0), { top: 0, bottom: 9 });
  assert.deepEqual(expandTo(e, 0, g, 3).get(0), { top: 0, bottom: 10 });
});

test("revealing a line that is shown changes nothing", () => {
  const g = { old: 1, new_: 1, size: 50 };
  const e: Expansion = new Map([[0, { top: 10, bottom: 5 }]]);
  assert.equal(expandTo(e, 0, g, 9), e);
  assert.equal(expandTo(e, 0, g, 45), e);
});
