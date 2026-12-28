import { diffArrays } from "diff";
import type * as A from "../api";
import { filePath, lineNo, type Line, type ParsedFile } from "../code/diffs.ts";
import { newNumber } from "../code/gaps.ts";
import { rowFile, rowLines, type Row, type Span } from "./diff-rows.ts";

/* Where a diff's files and lines are in a later one, as a push replaces the
   diff while it is read. */

/** A diff's files and the rows they are drawn as. */
export type Drawn = { files: readonly ParsedFile[]; rows: readonly Row[] };

/** Each file's place in the later diff, by its place in the earlier: the file
    with its path, or else the one renamed from the same path. */
export function matchFiles(before: readonly ParsedFile[], after: readonly ParsedFile[]): (number | undefined)[] {
  const byPath = new Map(after.map((p, i) => [filePath(p.file), i]));
  const byOld = new Map(after.flatMap((p, i) => (p.file.old ? [[p.file.old.path, i] as const] : [])));
  return before.map(({ file }) => byPath.get(filePath(file)) ?? (file.old && byOld.get(file.old.path)));
}

/** A line and the row that draws it, if its file isn't collapsed. */
type Placed = { line: Line; row: number | undefined };

/** The lines each file draws, by its place. A line on both sides of a split row is there once. */
function linesByFile(rows: readonly Row[]): Map<number, Placed[]> {
  const files = new Map<number, Placed[]>();
  rows.forEach((r, row) => {
    const file = rowFile(r);
    if (file === undefined) return;
    const lines = files.get(file) ?? [];
    for (const line of new Set(rowLines(r))) lines.push({ line, row });
    files.set(file, lines);
  });
  return files;
}

/** Lines are the same if their text is and both are deleted or both aren't. */
const textOf = ({ line }: Placed) => `${line.type === "del" ? "-" : " "}${line.text}`;

/** How many lines added and deleted between two diffs are looked for: the time
    grows with its square, to about 0.3 s for this many. */
const maxEditLength = 4000;

/** The lines that are in both lists, in order; none if the lists differ too much. */
function matchLines(before: readonly Placed[], after: readonly Placed[]): Map<Placed, Placed> {
  const same = new Map<Placed, Placed>();
  let b = 0;
  let a = 0;
  for (const part of diffArrays(before.map(textOf), after.map(textOf), { maxEditLength }) ?? []) {
    if (!part.added && !part.removed)
      for (let k = 0; k < part.value.length; k++) same.set(before[b + k]!, after[a + k]!);
    if (!part.added) b += part.value.length;
    if (!part.removed) a += part.value.length;
  }
  return same;
}

/** Finds what is in one diff in a later one. */
export function samePlaces(before: Drawn, after: Drawn) {
  const files = matchFiles(before.files, after.files);
  const linesBefore = linesByFile(before.rows);
  const linesAfter = linesByFile(after.rows);
  const drawnBefore = (file: number): Placed[] => {
    const drawn = linesBefore.get(file);
    if (drawn && drawn.length > 0) return drawn;
    const inHunks = before.files[file]!.hunks.flatMap((h) => h.lines.map((line) => ({ line, row: undefined })));
    linesBefore.set(file, inHunks);
    return inHunks;
  };
  const matched = new Map<number, Map<Placed, Placed>>();
  const matches = (file: number) => {
    const known = matched.get(file);
    if (known) return known;
    const to = files[file];
    const same = matchLines(drawnBefore(file), (to !== undefined && linesAfter.get(to)) || []);
    matched.set(file, same);
    return same;
  };
  const find = (is: (r: Row) => boolean) => {
    const row = after.rows.findIndex(is);
    return row < 0 ? undefined : row;
  };
  /** The row of the later diff that is one of the earlier's. */
  const row = (index: number): number | undefined => {
    const r = before.rows[index]!;
    switch (r.kind) {
      case "file": {
        const to = files[r.index];
        return to === undefined ? undefined : find((a) => a.kind === "file" && a.index === to);
      }
      case "line":
      case "pair": {
        const same = matches(r.file);
        const placed = (linesBefore.get(r.file) ?? []).filter((l) => l.row === index);
        return placed.map((l) => same.get(l)?.row).find((to) => to !== undefined);
      }
      case "thread":
        return find((a) => a.kind === "thread" && a.thread.n === r.thread.n);
      case "pending":
        return find((a) => a.kind === "pending" && a.pending.entry.id === r.pending.entry.id);
      case "composer":
        return find((a) => a.kind === "composer");
      case "hunk":
      case "tail":
      case "peek":
      case "note":
      case "end":
        return undefined;
    }
  };
  /** A line's number in the later diff, or that of the nearest line still there. */
  const line = (file: number, side: A.Side, n: number): number | undefined => {
    const to = files[file];
    if (to === undefined) return undefined;
    const was = before.files[file]!;
    const now = after.files[to]!;
    if (was === now) return n;
    const sameOld = was.file.old?.blob === now.file.old?.blob;
    if (sameOld && side.kind === "Old") return n;
    const lines = drawnBefore(file);
    const at = lines.findIndex((l) => lineNo(l.line, side) === n);
    if (at < 0) return undefined;
    const numberOf = (l: Placed | undefined) => {
      const same = l && matches(file).get(l);
      return same && lineNo(same.line, side);
    };
    const { line } = lines[at]!;
    const exact = numberOf(lines[at]) ?? (sameOld && line.type === "normal" ? newNumber(now.hunks, line.old) : undefined);
    if (exact !== undefined) return exact;
    for (let far = 1; far < lines.length; far++) {
      const near = numberOf(lines[at - far]) ?? numberOf(lines[at + far]);
      if (near !== undefined) return near;
    }
    return undefined;
  };
  return {
    files,
    row,
    /** Lines picked for a comment, in the later diff; undefined when their file isn't in it. */
    span: (s: Span): Span | undefined => {
      const file = files[s.file];
      const first = line(s.file, s.side, s.first);
      const last = line(s.file, s.side, s.last);
      if (file === undefined || first === undefined || last === undefined) return undefined;
      return { file, side: s.side, first: Math.min(first, last), last: Math.max(first, last) };
    },
  };
}

/** The rows on screen, first to last. */
export type Seen = { first: number; last: number };

/** Rows in the order to look for one to keep: those on screen, then up from them, then down. */
function* byNearness(rows: number, { first, last }: Seen): Generator<number> {
  for (let i = first; i <= last; i++) yield i;
  for (let i = first - 1; i >= 0; i--) yield i;
  for (let i = last + 1; i < rows; i++) yield i;
}

/** The row to keep in place as a diff is replaced, by its index in each: the
    first on screen that is in both, or else the nearest above, then below. */
export function rowToKeep(
  rows: number,
  seen: Seen,
  row: (index: number) => number | undefined,
): { was: number; now: number } | undefined {
  for (const was of byNearness(rows, seen)) {
    const now = row(was);
    if (now !== undefined) return { was, now };
  }
  return undefined;
}
