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
export function changeRun<T>(xs: readonly T[], i: number, line: (x: T) => Line | undefined) {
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

/** As `parse`, with the files that are the same in an earlier diff the same
    objects as there, so that what is kept by file, such as what is folded, stays. */
export function parseAfter(before: readonly ParsedFile[], d: A.Diff): ParsedFile[] {
  const known = new Map(before.map((p) => [JSON.stringify(p.file), p]));
  return d.files.map((f) => known.get(JSON.stringify(f)) ?? parseFile(f));
}

export function filePath(f: A.FileDiff): string {
  const v = f.new_ ?? f.old;
  if (!v) throw new Error("a file diff with neither side");
  return v.path;
}

/** A file's lines, without the newline that ends the last. */
export function splitLines(text: string): string[] {
  const lines = text.split("\n");
  if (lines[lines.length - 1] === "") lines.pop();
  return lines;
}
