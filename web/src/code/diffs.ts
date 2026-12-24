import parseDiff from "parse-diff";
import { diffWordsWithSpace } from "diff";
import type * as A from "../api";

/** A run of a changed line, and whether it is what changed within the line. */
export type Segment = { text: string; changed: boolean };

/** A line of a hunk, without its +/- prefix. A deleted or added line that
    replaces another carries segments marking the words that differ. */
export type Line =
  | { type: "normal"; old: number; new_: number; text: string }
  | { type: "del"; old: number; text: string; segments?: Segment[] }
  | { type: "add"; new_: number; text: string; segments?: Segment[] };

/** Lines [start, start + count) of one side of the diff, numbered from 1. */
export type Span = { start: number; count: number };

/** A hunk and the lines it covers on each side. Git numbers an empty side
    from the line before it; here it starts at the line after, so the hunk
    always ends at start + count. */
export type Hunk = { header: string; old: Span; new_: Span; lines: Line[] };

/** A file of the diff with its patch read into hunks, and how many lines it
    adds and deletes. */
export type ParsedFile = {
  file: A.FileDiff;
  hunks: Hunk[];
  additions: number;
  deletions: number;
};

/** Git's "\\ No newline at end of file" marker isn't a line of the file. */
const isLine = (c: parseDiff.Change) => !c.content.startsWith("\\");

function line(c: parseDiff.Change): Line {
  const text = c.content.slice(1);
  switch (c.type) {
    case "normal":
      return { type: "normal", old: c.ln1, new_: c.ln2, text };
    case "del":
      return { type: "del", old: c.ln, text };
    case "add":
      return { type: "add", new_: c.ln, text };
  }
}

/** Lines this long aren't diffed word by word. */
const longLine = 1000;

/** Below this share of text in common, a pair of lines reads as a rewrite,
    and highlighting words would only add noise. */
const minCommon = 0.4;

function markWords(del: Extract<Line, { type: "del" }>, add: Extract<Line, { type: "add" }>) {
  if (del.text.length > longLine || add.text.length > longLine) return;
  const parts = diffWordsWithSpace(del.text, add.text);
  const common = parts.filter((p) => !p.added && !p.removed).reduce((n, p) => n + p.value.length, 0);
  if (common / Math.max(del.text.length, add.text.length, 1) < minCommon) return;
  del.segments = parts.filter((p) => !p.added).map((p) => ({ text: p.value, changed: p.removed }));
  add.segments = parts.filter((p) => !p.removed).map((p) => ({ text: p.value, changed: p.added }));
}

type Del = Extract<Line, { type: "del" }>;
type Add = Extract<Line, { type: "add" }>;

/** The run of deleted lines from i and the run of added lines after it, and
    where they end; both empty when xs[i] is neither. */
function changeRun<T>(xs: readonly T[], i: number, line: (x: T) => Line | undefined) {
  const dels: Del[] = [];
  const adds: Add[] = [];
  for (; i < xs.length; i++) {
    const l = line(xs[i]!);
    if (l?.type !== "del") break;
    dels.push(l);
  }
  for (; i < xs.length; i++) {
    const l = line(xs[i]!);
    if (l?.type !== "add") break;
    adds.push(l);
  }
  return { dels, adds, next: i };
}

/** Pairs each run of deleted lines with the run of added lines after it, line
    by line, and marks the words that differ in each pair. */
function pairRuns(lines: Line[]) {
  let i = 0;
  while (i < lines.length) {
    const { dels, adds, next } = changeRun(lines, i, (l) => l);
    for (let k = 0; k < Math.min(dels.length, adds.length); k++) markWords(dels[k]!, adds[k]!);
    i = next === i ? i + 1 : next;
  }
}

const span = (start: number, count: number): Span => ({ start: count === 0 ? start + 1 : start, count });

function parseFile(file: A.FileDiff): ParsedFile {
  switch (file.changes.kind) {
    case "Binary":
      return { file, hunks: [], additions: 0, deletions: 0 };
    case "Text": {
      const hunks = parseDiff(file.changes.value).flatMap((f) =>
        f.chunks.map((c): Hunk => {
          const lines = c.changes.filter(isLine).map(line);
          pairRuns(lines);
          return {
            header: c.content,
            old: span(c.oldStart, c.oldLines),
            new_: span(c.newStart, c.newLines),
            lines,
          };
        }),
      );
      let additions = 0;
      let deletions = 0;
      for (const h of hunks)
        for (const l of h.lines) {
          if (l.type === "add") additions++;
          if (l.type === "del") deletions++;
        }
      return { file, hunks, additions, deletions };
    }
  }
}

/** A line's number on one side of the diff; undefined when it isn't on that side. */
export function lineNo(l: Line, side: A.Side): number | undefined {
  switch (l.type) {
    case "normal":
      return side.kind === "Old" ? l.old : l.new_;
    case "add":
      return side.kind === "New" ? l.new_ : undefined;
    case "del":
      return side.kind === "Old" ? l.old : undefined;
  }
}

/** Where a thread sits: lines on one side of a file. */
export type Lines = { side: A.Side; line_end: number };

/** The threads drawn after a line: those whose last line it is, on their side. */
export function endingAt<T extends Lines>(l: Line, threads: readonly T[]): T[] {
  return threads.filter((t) => lineNo(l, t.side) === t.line_end);
}

/** The blob whose lines fill a file's gaps: its new side, where it has an old
    side too and so can have unchanged lines the diff leaves out. */
export function contextBlob(p: ParsedFile): A.BlobId | undefined {
  const f = p.file;
  if (f.changes.kind === "Binary" || p.hunks.length === 0 || !f.old || !f.new_) return undefined;
  return f.new_.blob;
}

/** Whether the diff can draw a line, by its path and number on one side: it
    is in a hunk, or in a gap that can be filled. */
export function canDraw(files: readonly ParsedFile[], path: string, side: A.Side, line: number): boolean {
  return files.some(
    (p) =>
      pathOn(p.file, side) === path &&
      (contextBlob(p) !== undefined || p.hunks.some((h) => h.lines.some((l) => lineNo(l, side) === line))),
  );
}

/** The file's path on one side, if it has that side. */
export function pathOn(f: A.FileDiff, side: A.Side): string | undefined {
  switch (side.kind) {
    case "Old":
      return f.old?.path;
    case "New":
      return f.new_?.path;
  }
}

export const parse = (d: A.Diff): ParsedFile[] => d.files.map(parseFile);

export function filePath(f: A.FileDiff): string {
  const v = f.new_ ?? f.old;
  if (!v) throw new Error("a file diff with neither side");
  return v.path;
}

/** The blobs a file has in a diff, as ticking it viewed records them. */
export function fileBlobs(f: A.FileDiff): A.FileBlobs {
  if (f.old && f.new_) return { kind: "Changed", value: { old_blob: f.old.blob, new_blob: f.new_.blob } };
  if (f.new_) return { kind: "Added", value: f.new_.blob };
  if (f.old) return { kind: "Deleted", value: f.old.blob };
  throw new Error("a file diff with neither side");
}

type Sides = { old?: A.BlobId; new_?: A.BlobId };

function sides(b: A.FileBlobs): Sides {
  switch (b.kind) {
    case "Added":
      return { new_: b.value };
    case "Deleted":
      return { old: b.value };
    case "Changed":
      return { old: b.value.old_blob, new_: b.value.new_blob };
  }
}

/** Whether a file of a diff is viewed: ticked, by its path, with the blobs it has in this diff. */
export function isViewed(viewed: ReadonlyMap<string, A.ViewedFile>, f: A.FileDiff): boolean {
  const v = viewed.get(filePath(f));
  if (v === undefined) return false;
  const [ticked, shown] = [sides(v.blobs), sides(fileBlobs(f))];
  return ticked.old === shown.old && ticked.new_ === shown.new_;
}

export function statusLabel(s: A.FileStatus): string {
  switch (s.kind) {
    case "Added":
      return "Added";
    case "Deleted":
      return "Deleted";
    case "Modified":
      return "Modified";
    case "Renamed":
      return "Renamed";
    case "Copied":
      return "Copied";
    case "Type_changed":
      return "Type changed";
  }
}

/** A file's lines, without the newline that ends the last. */
export function splitLines(text: string): string[] {
  const lines = text.split("\n");
  if (lines[lines.length - 1] === "") lines.pop();
  return lines;
}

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

/** How much of a gap is shown: lines from its top, below the hunk above it,
    and from its bottom, above the hunk below it. */
export type Shown = { top: number; bottom: number };

/** The gaps of a file that are partly or wholly shown. */
export type Expansion = ReadonlyMap<GapIndex, Shown>;

/** Down shows more of a gap's top, up more of its bottom, all the rest of it. */
export type Expand = "up" | "down" | "all";

/** How many lines one step of expanding shows, as on GitHub. */
export const expandStep = 20;

const shownOf = (e: Expansion, i: GapIndex): Shown => e.get(i) ?? { top: 0, bottom: 0 };

const hidden = (g: Gap, s: Shown) => g.size - s.top - s.bottom;

export function expand(e: Expansion, i: GapIndex, g: Gap, how: Expand): Expansion {
  const s = shownOf(e, i);
  const step = Math.min(expandStep, hidden(g, s));
  const next = ((): Shown => {
    switch (how) {
      case "down":
        return { top: s.top + step, bottom: s.bottom };
      case "up":
        return { top: s.top, bottom: s.bottom + step };
      case "all":
        return { top: g.size - s.bottom, bottom: s.bottom };
    }
  })();
  return new Map(e).set(i, next);
}

/** The ways a gap can be expanded: none once it's all shown; one step that
    shows the rest when that's no more than a step; otherwise up from the
    hunk below it and down from the hunk above it, where there are those. */
export function expansions(g: Gap, s: Shown, i: GapIndex, hunks: number): Expand[] {
  const n = hidden(g, s);
  if (n <= 0) return [];
  if (n <= expandStep) return ["all"];
  if (i === 0) return ["up"];
  if (i === hunks) return ["down"];
  return ["down", "up"];
}

/** One step of expanding a file: which gap, and how. */
export type Step = { gap: GapIndex; how: Expand };

/** The step that shows a line the diff leaves out, if one is enough. Before the
    new side's lines are known, the gap below the last hunk may have any. */
export function stepTo(p: ParsedFile, lines: readonly string[] | undefined, e: Expansion, side: A.Side, line: number): Step | undefined {
  const known = gaps(p.hunks, lines);
  const last = p.hunks[p.hunks.length - 1];
  if (!lines && last) {
    known.push({ old: last.old.start + last.old.count, new_: last.new_.start + last.new_.count, size: Infinity });
  }
  const from = (g: Gap) => (side.kind === "Old" ? g.old : g.new_);
  const gap = known.findIndex((g) => from(g) <= line && line < from(g) + g.size);
  const g = known[gap];
  if (!g) return undefined;
  const s = shownOf(e, gap);
  const above = line - from(g) - s.top;
  const below = g.size - s.bottom - 1 - (line - from(g));
  const reach = { down: above, up: below, all: Math.min(above, below) };
  const how = expansions(g, s, gap, p.hunks.length)
    .filter((h) => reach[h] >= 0 && reach[h] < expandStep)
    .sort((a, b) => reach[a] - reach[b])[0];
  return how && { gap, how };
}

/** Lines drawn even where they are in a gap, first to last, as an unresolved thread is on them. */
export type Kept = { side: A.Side; first: number; last: number };

/** How many lines are drawn around those kept, as git has around a change. */
const keptContext = 3;

/** Lines [from, to) of a gap, counted from its first. */
type Part = { from: number; to: number };

/** The parts of a gap still hidden, in order. */
function hiddenParts(g: Gap, s: Shown, kept: readonly Kept[]): Part[] {
  return kept.reduce(
    (parts, { side, first, last }) => {
      const start = side.kind === "Old" ? g.old : g.new_;
      const from = first - start - keptContext;
      const to = last - start + 1 + keptContext;
      if (last < start || first >= start + g.size) return parts;
      return parts
        .flatMap((p) => [
          { from: p.from, to: Math.min(p.to, from) },
          { from: Math.max(p.from, to), to: p.to },
        ])
        .filter((p) => p.from < p.to);
    },
    [{ from: s.top, to: g.size - s.bottom }].filter((p) => p.from < p.to),
  );
}

/** Which of a gap's controls go with one of its hidden parts: down with the
    first, as it shows more below the hunk above, and up with the last. */
const partExpand = (expand: Expand[], part: number, parts: number): Expand[] =>
  expand.filter((how) => {
    switch (how) {
      case "down":
        return part === 0;
      case "up":
        return part === parts - 1;
      case "all":
        return true;
    }
  });

/** A row of a file's diff: a hunk's header, which carries the controls for
    the lines hidden above it; the controls for other hidden lines, below the
    last hunk or above lines kept in a gap, by which part of the gap they are;
    or a line. */
export type Item =
  | { kind: "hunk"; header: string; gap: GapIndex; expand: Expand[] }
  | { kind: "tail"; gap: GapIndex; part: number; expand: Expand[] }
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
    const s = shownOf(e, i);
    const expand = expansions(g, s, i, hunks.length);
    const h = hunks[i];
    if (h && g.size === 0) out.push({ kind: "hunk", header: h.header, gap: i, expand });
    const parts = hiddenParts(g, s, lines ? kept : []);
    let shownFrom = 0;
    parts.forEach(({ from, to }, part) => {
      out.push(...gapLines(g, shownFrom, from, lines));
      const how = partExpand(expand, part, parts.length);
      if (h && part === parts.length - 1) out.push({ kind: "hunk", header: h.header, gap: i, expand: how });
      else out.push({ kind: "tail", gap: i, part, expand: how });
      shownFrom = to;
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
