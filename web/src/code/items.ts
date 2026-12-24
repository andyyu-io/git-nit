import { type Line, type Hunk, changeRun } from "./diffs.ts";
import {
  type Gap,
  type GapIndex,
  gaps,
  type Part,
  type Expansion,
  type Expand,
  hiddenParts,
  expansions,
  type Kept,
  keptPart,
} from "./gaps.ts";

/** A row of a file's diff: a hunk's header, which carries the controls for
    the lines hidden above it; the controls for other hidden lines, below the
    last hunk or above lines shown within a gap; or a line. */
export type Item =
  | { kind: "hunk"; header: string; gap: GapIndex; hidden: Part; expand: Expand[] }
  | { kind: "tail"; gap: GapIndex; hidden: Part; expand: Expand[] }
  | { kind: "line"; line: Line };

function gapLines(g: Gap, from: number, to: number, lines: readonly string[] | undefined): Item[] {
  const out: Item[] = [];
  for (let k = from; k < to; k++) {
    const n = g.new_ + k;
    const text = lines?.[n - 1];
    if (text === undefined) throw new Error(`line ${n} of a gap isn't in the file`);
    out.push({ kind: "line", line: { type: "normal", old: g.old + k, new_: n, text } });
  }
  return out;
}

/** The rows of a file: in each gap, the lines shown, with the controls for
    what's still hidden where it is; then the hunk. A hunk's header is at the
    last hidden part of the gap above it, and goes once that is all shown.
    Lines are kept only once the new side's are known. */
export function items(
  hunks: Hunk[],
  lines: readonly string[] | undefined,
  e: Expansion,
  kept: readonly Kept[] = [],
): Item[] {
  const out: Item[] = [];
  gaps(hunks, lines).forEach((g, i) => {
    const h = hunks[i];
    if (h && g.size === 0) out.push({ kind: "hunk", header: h.header, gap: i, hidden: { from: 0, to: 0 }, expand: [] });
    const shown = [...(e.get(i) ?? []), ...(lines ? kept.flatMap((k) => keptPart(g, k)) : [])];
    let shownFrom = 0;
    hiddenParts(g, shown).forEach((hidden, part, parts) => {
      out.push(...gapLines(g, shownFrom, hidden.from, lines));
      const controls = { gap: i, hidden, expand: expansions(g, hidden, i, hunks.length) };
      if (h && part === parts.length - 1) out.push({ kind: "hunk", header: h.header, ...controls });
      else out.push({ kind: "tail", ...controls });
      shownFrom = hidden.to;
    });
    out.push(...gapLines(g, shownFrom, g.size, lines));
    for (const line of h?.lines ?? []) out.push({ kind: "line", line });
  });
  return out;
}

/** A row of the split view: a line of the old side beside one of the new.
    An unchanged line is on both sides, and deleted lines are paired with added
    ones as they are for marking words; a side is empty where a run is shorter. */
export type SplitItem =
  | Exclude<Item, { kind: "line" }>
  | { kind: "pair"; old?: Extract<Line, { type: "normal" | "del" }>; new_?: Extract<Line, { type: "normal" | "add" }> };

const itemLine = (item: Item): Line | undefined => (item.kind === "line" ? item.line : undefined);

export function split(items: Item[]): SplitItem[] {
  const out: SplitItem[] = [];
  let i = 0;
  while (i < items.length) {
    const item = items[i]!;
    switch (item.kind) {
      case "hunk":
      case "tail":
        out.push(item);
        i++;
        continue;
      case "line":
        break;
    }
    if (item.line.type === "normal") {
      out.push({ kind: "pair", old: item.line, new_: item.line });
      i++;
      continue;
    }
    const { dels, adds, next } = changeRun(items, i, itemLine);
    for (let k = 0; k < Math.max(dels.length, adds.length); k++) out.push({ kind: "pair", old: dels[k], new_: adds[k] });
    i = next;
  }
  return out;
}
