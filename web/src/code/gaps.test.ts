import { test } from "node:test";
import assert from "node:assert/strict";
import type * as A from "../api.ts";
import { parse, type Hunk } from "./diffs.ts";
import { carryExpansion, expand, gaps, newNumber, stepTo, type Expand, type Expansion, type Kept } from "./gaps.ts";
import { items } from "./items.ts";
import { hunks } from "./testing.ts";

const numbered = (n: number) => Array.from({ length: n }, (_, i) => `line ${i + 1}`);
const text = (lines: string[]) => lines.map((l) => `${l}\n`).join("");
const change = (lines: string[], at: number[]) => lines.map((l, i) => (at.includes(i + 1) ? `changed ${i + 1}` : l));

const before = numbered(100);
const after = change(before, [30, 70]);
const twoHunks = hunks(text(before), text(after));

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

test("the gap below the last hunk is known only with the file's lines", () => {
  assert.deepEqual(gaps(twoHunks, undefined), [
    { old: 1, new_: 1, size: 26 },
    { old: 34, new_: 34, size: 33 },
  ]);
  assert.deepEqual(gaps(twoHunks, after).at(-1), { old: 74, new_: 74, size: 27 });
});

test("a line is one step away when a step from a hunk shows it", () => {
  const [parsed] = parse({
    from_: "0",
    to_: "1",
    files: [{ status: { kind: "Modified" }, changes: { kind: "Text", value: "" }, generated: false }],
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

test("what is expanded stays so in a diff with other hunks, by the old side's lines", () => {
  const pushed = ["added a", "added b", ...change(before, [30, 45, 70])];
  const hs = hunks(text(before), text(pushed));
  const shown = (e: Expansion, hs: Hunk[], lines: string[]) =>
    items(hs, lines, e).flatMap((r) => (r.kind === "line" && r.line.type === "normal" ? [r.line.old] : []));
  const e = press(press(none, 1, "down"), 2, "down");
  const drawn = new Set(shown(carryExpansion(e, twoHunks, hs), hs, pushed));
  const kept = shown(e, twoHunks, after).filter((n) => n !== 45);
  assert.deepEqual(kept.filter((n) => !drawn.has(n)), []);
  assert.equal(drawn.has(60), false);
  assert.equal(drawn.has(95), false);
});

test("an unchanged line that a diff leaves out has its new number", () => {
  const hs = hunks(text(before), text(["added a", "added b", ...after]));
  assert.equal(newNumber(hs, 50), 52);
  assert.equal(newNumber(hs, 90), 92);
  assert.equal(newNumber(hs, 30), undefined);
});
