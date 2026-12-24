import type * as A from "../api";
import type { ParsedFile } from "../code/diffs";
import type { LineRef } from "../lib/links";
import { contentRows, linesDrawn, type Context, type DiffMode, type Row } from "./diff-rows";

/** The rows of each file of a diff, under its header. They are kept until what
    they are made from changes, so that expanding one file doesn't make the
    others' again. */
export function createFileRows(mode: () => DiffMode, contextOf: (p: ParsedFile, index: number) => Context) {
  const made = new WeakMap<ParsedFile, { index: number; context: Context; mode: DiffMode; rows: Row[] }>();
  const drawn = new WeakMap<Row[], Record<A.Side["kind"], ReadonlySet<number>>>();
  const rowsOf = (p: ParsedFile, index: number): Row[] => {
    const context = contextOf(p, index);
    const had = made.get(p);
    if (
      had &&
      had.index === index &&
      had.mode === mode() &&
      had.context.lines === context.lines &&
      had.context.expansion === context.expansion &&
      had.context.notes === context.notes
    )
      return had.rows;
    const rows = contentRows(p, index, context, mode());
    made.set(p, { index, context, mode: mode(), rows });
    return rows;
  };
  return {
    rowsOf,
    /** Whether a file's rows, collapsed or not, have a line. */
    draws: (p: ParsedFile, index: number, { side, line }: LineRef): boolean => {
      const rows = rowsOf(p, index);
      const lines = drawn.get(rows) ?? linesDrawn(rows);
      drawn.set(rows, lines);
      return lines[side.kind].has(line);
    },
  };
}
