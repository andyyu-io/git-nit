import { createMemo } from "solid-js";
import type * as A from "../api";
import { pathOn, type ParsedFile } from "../code/diffs";
import { currentLines } from "../threads/anchors";
import { pendingThreads, type Drafting } from "../threads/draft";
import type { Note, Row } from "./diff-rows";

/** A note, and the object it is of: while that is the same object, the note looks the same. */
type Noted = { of: object; note: Note };

type ComposerRow = Extract<Row, { kind: "composer" }>;

/** What each file of a diff draws under its lines: threads, drafted threads
    and the comment box. A file's notes are the same array until one of them
    changes, so that its rows aren't made again. */
export function createNotes(
  threads: () => readonly A.Thread[],
  drafting: () => Drafting | undefined,
  box: () => ComposerRow | undefined,
): (p: ParsedFile, index: number) => readonly Note[] {
  const drafted = createMemo(() => {
    const d = drafting();
    return d ? pendingThreads(d) : [];
  });
  const kept = new WeakMap<ParsedFile, { index: number; of: readonly object[]; notes: Note[] }>();
  /** A note under the lines something is on now, if they are in the file. */
  const under = (p: ParsedFile, on: { side: A.Side; anchor: A.Anchor }, of: object, row: Row): Noted[] => {
    const lines = currentLines(on);
    if (!lines || lines.path !== pathOn(p.file, on.side)) return [];
    return [{ of, note: { side: on.side, line_end: lines.line_end, row } }];
  };
  const composerIn = (index: number): Noted[] => {
    const row = box();
    return row?.file === index ? [{ of: row, note: { side: row.span.side, line_end: row.span.last, row } }] : [];
  };
  return (p, index) => {
    const found = [
      ...threads().flatMap((thread) => under(p, thread, thread, { kind: "thread", thread, file: index })),
      ...drafted().flatMap((pending) => under(p, pending.start, pending, { kind: "pending", pending, file: index })),
      ...composerIn(index),
    ];
    const had = kept.get(p);
    if (
      had &&
      had.index === index &&
      had.of.length === found.length &&
      had.of.every((of, i) => of === found[i]!.of)
    )
      return had.notes;
    const notes = found.map((n) => n.note);
    kept.set(p, { index, of: found.map((n) => n.of), notes });
    return notes;
  };
}
