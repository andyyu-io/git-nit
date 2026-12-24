import { test } from "node:test";
import assert from "node:assert/strict";
import type * as A from "../api.ts";
import { expand, gaps, type Expand, type Expansion, type Kept } from "./gaps.ts";
import { items, split, type Item, type SplitItem } from "./items.ts";
import { hunks } from "./testing.ts";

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

