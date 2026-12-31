import type * as A from "../api";
import type { Hunk, ParsedFile } from "./diffs.ts";

/** Unchanged lines the diff leaves out, before the first hunk, between two,
    or after the last: lines [new_, new_ + size) of the new side, which are
    [old, old + size) of the old. */
export type Gap = { old: number; new_: number; size: number };

/** Which gap of a file: gap i is above hunk i, gap hunks.length below the last. */
export type GapIndex = number;

/** The gaps of a file's hunks. The gap below the last hunk is there only when
    the new side's lines are known, since the diff doesn't say where the file
    ends. */
export function gaps(hunks: Hunk[], lines: readonly string[] | undefined): Gap[] {
  const out: Gap[] = [];
  let old = 1;
  let new_ = 1;
  for (const h of hunks) {
    out.push({ old, new_, size: h.new_.start - new_ });
    old = h.old.start + h.old.count;
    new_ = h.new_.start + h.new_.count;
  }
  if (lines && hunks.length > 0) out.push({ old, new_, size: lines.length - new_ + 1 });
  return out;
}

/** Lines [from, to) of a gap, counted from its first. */
export type Part = { from: number; to: number };

/** The parts of a file's gaps that are expanded. They can overlap. */
export type Expansion = ReadonlyMap<GapIndex, readonly Part[]>;

/** Down shows more from the top of a hidden part, up more from its bottom, all the rest of it. */
export type Expand = "up" | "down" | "all";

/** One step of expanding a file: which hidden part of which gap, and how. */
export type Step = { gap: GapIndex; hidden: Part; how: Expand };

/** How many lines one step of expanding shows, as on GitHub. */
export const expandStep = 20;

/** The lines a step shows. */
function shownBy({ hidden, how }: Step): Part {
  switch (how) {
    case "down":
      return { from: hidden.from, to: Math.min(hidden.from + expandStep, hidden.to) };
    case "up":
      return { from: Math.max(hidden.to - expandStep, hidden.from), to: hidden.to };
    case "all":
      return hidden;
  }
}

export const expand = (e: Expansion, step: Step): Expansion =>
  new Map(e).set(step.gap, [...(e.get(step.gap) ?? []), shownBy(step)]);

/** The parts of a gap still hidden, in order, when some are shown. */
export const hiddenParts = (g: Gap, shown: readonly Part[]): Part[] =>
  shown.reduce(
    (parts, s) =>
      parts
        .flatMap((p) => [
          { from: p.from, to: Math.min(p.to, s.from) },
          { from: Math.max(p.from, s.to), to: p.to },
        ])
        .filter((p) => p.from < p.to),
    [{ from: 0, to: g.size }].filter((p) => p.from < p.to),
  );

/** The ways a hidden part of a gap can be expanded: one step that shows it all
    when that's no more than a step; otherwise down from the lines above it and
    up from those below it, where there are those. */
export function expansions(g: Gap, { from, to }: Part, i: GapIndex, hunks: number): Expand[] {
  if (to - from <= expandStep) return ["all"];
  const above = from > 0 || i > 0;
  const below = to < g.size || i < hunks;
  return [...(above ? (["down"] as const) : []), ...(below ? (["up"] as const) : [])];
}

/** The gaps of a file whose new side isn't known: the one below the last hunk may have any line. */
function openGaps(hunks: Hunk[]): Gap[] {
  const last = hunks[hunks.length - 1];
  const known = gaps(hunks, undefined);
  return last
    ? [...known, { old: last.old.start + last.old.count, new_: last.new_.start + last.new_.count, size: Infinity }]
    : known;
}

/** What is expanded of a file, in another diff of it from the same old side,
    whose lines have the same numbers in both. */
export function carryExpansion(e: Expansion, before: Hunk[], after: Hunk[]): Expansion {
  const from = openGaps(before);
  const shown = [...e].flatMap(([gap, parts]) =>
    parts.map((p) => ({ from: from[gap]!.old + p.from, to: from[gap]!.old + p.to })),
  );
  return new Map(
    openGaps(after).flatMap((g, gap): [GapIndex, Part[]][] => {
      const parts = shown
        .map((s) => ({ from: Math.max(s.from - g.old, 0), to: Math.min(s.to - g.old, g.size) }))
        .filter((p) => p.from < p.to);
      return parts.length > 0 ? [[gap, parts]] : [];
    }),
  );
}

/** The new side's number of an unchanged line that a diff leaves out, by its
    old one; undefined when the line is in a hunk. */
export function newNumber(hunks: Hunk[], old: number): number | undefined {
  const g = openGaps(hunks).find((g) => g.old <= old && old < g.old + g.size);
  return g && g.new_ + old - g.old;
}

/** The step that shows a line the diff leaves out, if one is enough. Before the
    new side's lines are known, the gap below the last hunk may have any. */
export function stepTo(p: ParsedFile, lines: readonly string[] | undefined, e: Expansion, side: A.Side, line: number): Step | undefined {
  const known = lines ? gaps(p.hunks, lines) : openGaps(p.hunks);
  const start = (g: Gap) => (side.kind === "Old" ? g.old : g.new_);
  const gap = known.findIndex((g) => start(g) <= line && line < start(g) + g.size);
  const g = known[gap];
  if (!g) return undefined;
  const at = line - start(g);
  const hidden = hiddenParts(g, e.get(gap) ?? []).find((h) => h.from <= at && at < h.to);
  if (!hidden) return undefined;
  const reach = { down: at - hidden.from, up: hidden.to - 1 - at, all: 0 };
  const how = expansions(g, hidden, gap, p.hunks.length)
    .filter((h) => reach[h] < expandStep)
    .sort((a, b) => reach[a] - reach[b])[0];
  return how && { gap, hidden, how };
}

/** Lines drawn even where they are in a gap, first to last, as an unresolved thread is on them. */
export type Kept = { side: A.Side; first: number; last: number };

/** How many lines are drawn around those kept, as git has around a change. */
const keptContext = 3;

/** The part of a gap that kept lines show, which may run past its ends; none for lines in another. */
export function keptPart(g: Gap, { side, first, last }: Kept): Part[] {
  const start = side.kind === "Old" ? g.old : g.new_;
  if (last < start || first >= start + g.size) return [];
  return [{ from: first - start - keptContext, to: last - start + 1 + keptContext }];
}
