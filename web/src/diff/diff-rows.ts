import type * as A from "../api";
import { currentLines } from "../threads/anchors.ts";
import { startsCollapsed } from "../threads/collapsed-threads.ts";
import { filePath, endingAt, lineNo, type Line, type ParsedFile } from "../code/diffs.ts";
import { items, split, type Item, type SplitItem } from "../code/items.ts";
import type { Expand, Expansion, GapIndex, Kept, Part } from "../code/gaps.ts";
import type { LineRef } from "../lib/links";
import { peekHeight } from "../code/peek-layout.ts";
import type { PendingThread } from "../threads/draft";
import { columns, wrappedRows } from "../code/wrap.ts";

/** One row of the diff as it is drawn. Threads, drafted threads and the
    comment box are measured once drawn, and so are lines, which wrap;
    every other row has a fixed height. */
export type Row =
  | { kind: "file"; parsed: ParsedFile; index: number; collapsed: boolean }
  | { kind: "hunk"; header: string; file: number; gap: GapIndex; hidden: Part; expand: Expand[] }
  | { kind: "tail"; file: number; gap: GapIndex; hidden: Part; expand: Expand[] }
  | { kind: "line"; line: Line; file: number; path: string }
  | { kind: "pair"; pair: Extract<SplitItem, { kind: "pair" }>; file: number; path: string }
  | { kind: "thread"; thread: A.Thread; file: number }
  | { kind: "pending"; pending: PendingThread; file: number }
  | { kind: "composer"; span: Span; file: number }
  | { kind: "peek"; file: number }
  | { kind: "note"; text: string }
  | { kind: "end"; collapsed: boolean };

const lineHeight = 24;

/** A row's height, or an estimate until it is measured. */
export function rowHeight(row: Row): number {
  switch (row.kind) {
    case "file":
      return 42;
    case "hunk":
    case "tail":
      return row.expand.length > 1 ? 40 : 28;
    case "line":
    case "pair":
      return lineHeight;
    case "thread":
      return startsCollapsed(row.thread.state) ? 52 : 56 + 72 * row.thread.comments.length;
    case "pending":
      return 110;
    case "composer":
      return 170;
    case "peek":
      return peekHeight;
    case "note":
      return 40;
    case "end":
      return 16;
  }
}

const lineColumns = new WeakMap<Line, number>();

/** The columns a line's text takes, worked out once per line. */
function columnsOf(l: Line): number {
  let n = lineColumns.get(l);
  if (n === undefined) {
    n = columns(l.text);
    lineColumns.set(l, n);
  }
  return n;
}

/** The columns of a row's longest line; 0 for a row that isn't lines. */
function rowColumns(row: Row): number {
  switch (row.kind) {
    case "line":
      return columnsOf(row.line);
    case "pair":
      return Math.max(row.pair.old ? columnsOf(row.pair.old) : 0, row.pair.new_ ? columnsOf(row.pair.new_) : 0);
    case "file":
    case "hunk":
    case "tail":
    case "thread":
    case "pending":
    case "composer":
    case "peek":
    case "note":
    case "end":
      return 0;
  }
}

/** A row's estimated height when lines wrap at `width` columns. */
export function wrappedHeight(row: Row, width: number): number {
  switch (row.kind) {
    case "line":
    case "pair":
      return lineHeight * wrappedRows(rowColumns(row), width);
    case "file":
    case "hunk":
    case "tail":
    case "thread":
    case "pending":
    case "composer":
    case "peek":
    case "note":
    case "end":
      return rowHeight(row);
  }
}

/** The file a row belongs to, by index, if it is one file's. */
export function rowFile(row: Row): number | undefined {
  switch (row.kind) {
    case "file":
      return row.index;
    case "hunk":
    case "tail":
    case "line":
    case "pair":
    case "thread":
    case "pending":
    case "composer":
    case "peek":
      return row.file;
    case "note":
    case "end":
      return undefined;
  }
}

/** How the diff is drawn: one column of lines, or the old side beside the new. */
export type DiffMode = "unified" | "split";

export const oldSide: LineRef["side"] = { kind: "Old" };

export const newSide: LineRef["side"] = { kind: "New" };

function splitRow(item: SplitItem, file: number, path: string): Row {
  switch (item.kind) {
    case "hunk":
      return { ...item, file };
    case "tail":
      return { ...item, file };
    case "pair":
      return { kind: "pair", pair: item, file, path };
  }
}

/** Lines picked on one side of a file, first to last. */
export type Span = { file: number; side: A.Side; first: number; last: number };

/** Whether a line, or the half of it on one side, is among the lines picked. */
export function isPicked(span: Span | undefined, file: number, l: Line, side?: A.Side): boolean {
  if (!span || span.file !== file || (side && side.kind !== span.side.kind)) return false;
  const n = lineNo(l, span.side);
  return n !== undefined && span.first <= n && n <= span.last;
}

/** A row drawn under the line its lines end on: a thread, a drafted thread or
    the comment box. */
export type Note = { side: A.Side; line_end: number; row: Row };

const rowsOf = (notes: readonly Note[]) => notes.map((n) => n.row);

/** The side's notes among those ending at a line. */
const onSide = (notes: readonly Note[], side: A.Side["kind"]) => notes.filter((n) => n.side.kind === side);

/** Rows with each note drawn after the line it ends on. */
function withNotes(rows: Row[], notes: readonly Note[]): Row[] {
  if (notes.length === 0) return rows;
  return rows.flatMap((r) => [r, ...notesAfter(r, notes)]);
}

function notesAfter(r: Row, notes: readonly Note[]): Row[] {
  switch (r.kind) {
    case "line":
      return rowsOf(endingAt(r.line, notes));
    case "pair":
      return rowsOf([
        ...(r.pair.old ? endingAt(r.pair.old, onSide(notes, "Old")) : []),
        ...(r.pair.new_ ? endingAt(r.pair.new_, onSide(notes, "New")) : []),
      ]);
    case "file":
    case "hunk":
    case "tail":
    case "thread":
    case "pending":
    case "composer":
    case "peek":
    case "note":
    case "end":
      return [];
  }
}

function itemRow(item: Item, file: number, path: string): Row {
  switch (item.kind) {
    case "hunk":
      return { ...item, file };
    case "tail":
      return { ...item, file };
    case "line":
      return { kind: "line", line: item.line, file, path };
  }
}

const keptLines = (t: { anchor: A.Anchor; side: A.Side }): Kept[] => {
  const at = currentLines(t);
  return at ? [{ side: t.side, first: at.line_start, last: at.line_end }] : [];
};

/** The lines a row drawn under them keeps in the diff: an unresolved or drafted thread's. */
export function keptBy(row: Row): Kept[] {
  switch (row.kind) {
    case "thread":
      return row.thread.state.kind === "Resolved" ? [] : keptLines(row.thread);
    case "pending":
      return keptLines(row.pending.start);
    case "file":
    case "hunk":
    case "tail":
    case "line":
    case "pair":
    case "composer":
    case "peek":
    case "note":
    case "end":
      return [];
  }
}

/** What's known of a file beyond its diff: its new side's lines, once
    fetched, which of its gaps are expanded, and what is drawn under its lines. */
export type Context = { lines?: readonly string[]; expansion: Expansion; notes: readonly Note[] };

function textRows(p: ParsedFile, index: number, context: Context, mode: DiffMode): Row[] {
  const kept = context.notes.flatMap((n) => keptBy(n.row));
  const its = items(p.hunks, context.lines, context.expansion, kept);
  const path = filePath(p.file);
  switch (mode) {
    case "unified":
      return its.map((item) => itemRow(item, index, path));
    case "split":
      return split(its).map((item) => splitRow(item, index, path));
  }
}

export function contentRows(p: ParsedFile, index: number, context: Context, mode: DiffMode): Row[] {
  const f = p.file;
  switch (f.changes.kind) {
    case "Binary":
      return [{ kind: "note", text: "Binary file not shown." }];
    case "Text":
      if (p.hunks.length === 0) return [{ kind: "note", text: noLinesNote(f) }];
      return withNotes(textRows(p, index, context, mode), context.notes);
  }
}

function noLinesNote(f: A.FileDiff): string {
  switch (f.status.kind) {
    case "Renamed":
      return "File renamed without changes.";
    case "Copied":
      return "File copied without changes.";
    case "Added":
      return "Empty file added.";
    case "Deleted":
      return "Empty file deleted.";
    case "Modified":
    case "Type_changed":
      return "File mode changed.";
  }
}

type Layout = { rows: Row[]; fileRows: number[] };

/** The rows of the diff, its files drawn in the order of `places`, with
    collapsed files drawn as their header alone; and which row each file's
    header is, by the file's place in the diff. */
export function layout(
  files: ParsedFile[],
  places: readonly number[],
  collapsed: ReadonlySet<number>,
  content: (p: ParsedFile, index: number) => Row[],
): Layout {
  const rows: Row[] = [];
  const fileRows: number[] = [];
  for (const index of places) {
    const parsed = files[index]!;
    const isCollapsed = collapsed.has(index);
    fileRows[index] = rows.length;
    rows.push({ kind: "file", parsed, index, collapsed: isCollapsed });
    if (!isCollapsed) rows.push(...content(parsed, index));
    rows.push({ kind: "end", collapsed: isCollapsed });
  }
  return { rows, fileRows };
}

/** The file at a position, given where each starts, in order: the last that starts there
    or above, to a pixel, as scrolling to one can land just short of it. */
export function fileAt(tops: readonly number[], at: number): number {
  return Math.max(0, tops.filter((top) => top <= at + 1).length - 1);
}

/** The file, or the line of one, that the URL's fragment names. */
export type Target = { file: number; line?: LineRef };

export const sameTarget = (a: Target | undefined, b: Target | undefined) =>
  a?.file === b?.file && a?.line?.side.kind === b?.line?.side.kind && a?.line?.line === b?.line?.line;

/** The lines a row draws. */
function rowLines(row: Row): Line[] {
  switch (row.kind) {
    case "line":
      return [row.line];
    case "pair":
      return [row.pair.old, row.pair.new_].filter((l) => l !== undefined);
    case "file":
    case "hunk":
    case "tail":
    case "thread":
    case "pending":
    case "composer":
    case "peek":
    case "note":
    case "end":
      return [];
  }
}

export const isTarget = (row: Row, t: Target | undefined): boolean =>
  rowLines(row).some((l) => isTargetLine(l, rowFile(row), t));

function isTargetLine(l: Line | undefined, file: number | undefined, t: Target | undefined): boolean {
  if (!l || !t?.line || file !== t.file) return false;
  return lineNo(l, t.line.side) === t.line.line;
}

/** Whether one half of a split row is the target: a line on that half's side. */
export function isTargetHalf(l: Line | undefined, side: LineRef["side"], file: number, t: Target | undefined): boolean {
  return t?.line?.side.kind === side.kind && isTargetLine(l, file, t);
}

/** The numbers of the lines that rows draw on each side. */
export function linesDrawn(rows: readonly Row[]): Record<A.Side["kind"], ReadonlySet<number>> {
  const lines = rows.flatMap(rowLines);
  const on = (side: LineRef["side"]) => new Set(lines.flatMap((l) => lineNo(l, side) ?? []));
  return { Old: on(oldSide), New: on(newSide) };
}

/** Whether a row's height is measured rather than fixed. */
export function measured(row: Row): boolean {
  switch (row.kind) {
    case "thread":
    case "pending":
    case "composer":
    case "line":
    case "pair":
      return true;
    case "file":
    case "hunk":
    case "tail":
    case "peek":
    case "note":
    case "end":
      return false;
  }
}

/** A line's place in its file, unique among the file's lines. */
function lineKey(l: Line | undefined): string {
  if (!l) return "";
  switch (l.type) {
    case "normal":
      return `${l.old}=${l.new_}`;
    case "add":
      return `+${l.new_}`;
    case "del":
      return `-${l.old}`;
  }
}

const lineKeys = new WeakMap<Row, string>();

/** A line's key, made once per row: the virtualizer asks for every row's key
    each time it lays them out. */
function textKey(row: Extract<Row, { kind: "line" | "pair" }>): string {
  let key = lineKeys.get(row);
  if (key === undefined) {
    key =
      row.kind === "line"
        ? `line ${row.file} ${lineKey(row.line)}`
        : `pair ${row.file} ${lineKey(row.pair.old)} ${lineKey(row.pair.new_)}`;
    lineKeys.set(row, key);
  }
  return key;
}

/** The virtualizer's key for a row: a measured row keeps its height by its
    own key wherever it moves, as files above it collapse or expand. Going back
    finds the row that was at the top by it too, so only rows too small to
    matter there go by their place. */
export function rowKey(row: Row, index: number): string | number {
  switch (row.kind) {
    case "thread":
      return `thread ${row.thread.n}`;
    case "pending":
      return `pending ${row.pending.entry.id}`;
    case "composer":
      return "composer";
    case "peek":
      return "peek";
    case "line":
    case "pair":
      return textKey(row);
    case "file":
      return `file ${row.index}`;
    case "hunk":
      return `hunk ${row.file} ${row.gap}`;
    case "tail":
      return `tail ${row.file} ${row.gap} ${row.hidden.from}`;
    case "note":
    case "end":
      return index;
  }
}
