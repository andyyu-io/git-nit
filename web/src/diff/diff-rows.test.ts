import { test } from "node:test";
import assert from "node:assert/strict";
import { createTwoFilesPatch } from "diff";
import type * as A from "../api";
import {
  contentRows,
  fileAt,
  hasUnresolved,
  isTarget,
  isTargetHalf,
  layout,
  linesDrawn,
  newSide,
  oldSide,
  rowHeight,
  rowKey,
  unresolved,
  type Context,
  type DiffMode,
  type Note,
  type Row,
  type Target,
} from "./diff-rows.ts";
import { parse, type ParsedFile } from "../code/diffs.ts";

const version = (path: string): A.FileVersion => ({ path, blob: "0", mode: { kind: "Regular" } });

const textChange = (before: string, after: string): A.FileDiff["changes"] => {
  const patch = createTwoFilesPatch("a", "b", before, after, "", "", { context: 3 });
  return { kind: "Text", value: patch.includes("@@") ? patch.slice(patch.indexOf("@@")) : "" };
};

function parsed(path: string, changes: A.FileDiff["changes"], status: A.FileStatus = { kind: "Modified" }): ParsedFile {
  const file: A.FileDiff = { status, old: version(path), new_: version(path), changes, generated: false };
  return parse({ from_: "0", to_: "1", files: [file] })[0]!;
}

const lines = (...ls: string[]) => ls.map((l) => `${l}\n`).join("");

/** Line 2 is replaced and line 4 is added, so later lines are one further down on the new side. */
const io = parsed("io.ts", textChange(lines("a", "b", "c", "d"), lines("a", "B", "c", "new", "d")));

const plain: Context = { expansion: new Map(), notes: [] };
const withNotes = (...notes: Note[]): Context => ({ ...plain, notes });

/** The comment box under a line, which stands for anything drawn there. */
const box = (side: A.Side, line: number): Note => ({
  side,
  line_end: line,
  row: { kind: "composer", file: 0, span: { file: 0, side, first: line, last: line } },
});

type Line = Extract<Row, { kind: "line" }>["line"];

function lineSketch(l: Line | undefined): string {
  switch (l?.type) {
    case undefined:
      return "none";
    case "normal":
      return `${l.old}=${l.new_}`;
    case "del":
      return `-${l.old}`;
    case "add":
      return `+${l.new_}`;
  }
}

/** Each row in short: a line by its numbers, a pair by its halves, any other by its kind. */
const sketch = (rows: readonly Row[]) =>
  rows.map((r) => {
    switch (r.kind) {
      case "line":
        return lineSketch(r.line);
      case "pair":
        return `${lineSketch(r.pair.old)} | ${lineSketch(r.pair.new_)}`;
      default:
        return r.kind;
    }
  });

const rowsOf = (mode: DiffMode, context = plain) => contentRows(io, 0, context, mode);

test("a unified file has a row for each line", () => {
  assert.deepEqual(sketch(rowsOf("unified")), ["hunk", "1=1", "-2", "+2", "3=3", "+4", "4=5"]);
});

test("a split file has a line's two sides in one row", () => {
  assert.deepEqual(sketch(rowsOf("split")), ["hunk", "1=1 | 1=1", "-2 | +2", "3=3 | 3=3", "none | +4", "4=5 | 4=5"]);
});

test("a file with no lines to show says why", () => {
  const note = (p: ParsedFile) => contentRows(p, 0, plain, "unified").map((r) => r.kind === "note" && r.text);
  assert.deepEqual(note(parsed("logo.png", { kind: "Binary" })), ["Binary file not shown."]);
  assert.deepEqual(note(parsed("run.sh", textChange("a\n", "a\n"))), ["File mode changed."]);
  assert.deepEqual(note(parsed("empty", textChange("", ""), { kind: "Added" })), ["Empty file added."]);
});

test("a collapsed file is its header and end alone", () => {
  const files = [io, parsed("b.ts", textChange("x\n", "y\n"))];
  const content = (p: ParsedFile, index: number) => contentRows(p, index, plain, "unified");
  const open = layout(files, [0, 1], new Set(), content);
  assert.deepEqual(open.fileRows, [0, 9]);
  assert.deepEqual(sketch(open.rows.slice(9)), ["file", "hunk", "-1", "+1", "end"]);
  const shut = layout(files, [0, 1], new Set([0]), content);
  assert.deepEqual(shut.fileRows, [0, 2]);
  assert.deepEqual(sketch(shut.rows), ["file", "end", "file", "hunk", "-1", "+1", "end"]);
  assert.deepEqual(
    shut.rows.flatMap((r) => (r.kind === "file" || r.kind === "end" ? [r.collapsed] : [])),
    [true, true, false, false],
  );
});

test("files are drawn in the order of their places, and keep those", () => {
  const files = [io, parsed("b.ts", textChange("x\n", "y\n"))];
  const content = (p: ParsedFile, index: number) => contentRows(p, index, plain, "unified");
  const { rows, fileRows } = layout(files, [1, 0], new Set(), content);
  assert.deepEqual(fileRows, [5, 0]);
  assert.deepEqual(rows.flatMap((r) => (r.kind === "file" ? [[r.index, r.parsed.file.new_?.path]] : [])), [
    [1, "b.ts"],
    [0, "io.ts"],
  ]);
});

test("a note is under the line its side numbers", () => {
  const under = (mode: DiffMode, note: Note) => {
    const rows = sketch(rowsOf(mode, withNotes(note)));
    return rows[rows.indexOf("composer") - 1];
  };
  assert.equal(under("unified", box(oldSide, 2)), "-2");
  assert.equal(under("unified", box(newSide, 2)), "+2");
  assert.equal(under("unified", box(oldSide, 4)), "4=5");
  assert.equal(under("unified", box(newSide, 4)), "+4");
  assert.equal(under("split", box(oldSide, 4)), "4=5 | 4=5");
  assert.equal(under("split", box(newSide, 4)), "none | +4");
});

test("both sides' notes on a split row are under it once each, the old side's first", () => {
  const rows = rowsOf("split", withNotes(box(newSide, 3), box(oldSide, 3)));
  assert.deepEqual(sketch(rows).slice(3, 6), ["3=3 | 3=3", "composer", "composer"]);
  assert.deepEqual(
    rows.flatMap((r) => (r.kind === "composer" ? [r.span.side.kind] : [])),
    ["Old", "New"],
  );
});

test("a note on a line the diff leaves out isn't drawn", () => {
  assert.deepEqual(sketch(rowsOf("unified", withNotes(box(newSide, 90)))), sketch(rowsOf("unified")));
});

const thread = (state: A.ThreadState["kind"], line: number): Note => ({
  side: newSide,
  line_end: line,
  row: {
    kind: "thread",
    file: 0,
    thread: {
      review: 1,
      n: 1,
      patchset: 1,
      commit: "h1",
      path: "far.ts",
      side: newSide,
      line_start: line,
      line_end: line,
      quoted: "",
      created_by: { kind: { kind: "Person" }, name: "ann" },
      created_at: "2026-01-01T00:00:00Z",
      anchor: { kind: "Current", value: { path: "far.ts", line_start: line, line_end: line } },
      state: { kind: state },
      valid_transitions: [],
      comments: [],
    },
  },
});

test("an unresolved thread in a gap is drawn with the lines around it, and a resolved one isn't", () => {
  const before = Array.from({ length: 60 }, (_, i) => `${i + 1}`);
  const after = ["changed", ...before.slice(1)];
  const far = parsed("far.ts", textChange(lines(...before), lines(...after)));
  for (const mode of ["unified", "split"] as const) {
    const rows = (state: A.ThreadState["kind"]) =>
      contentRows(far, 0, { lines: after, expansion: new Map(), notes: [thread(state, 40)] }, mode);
    const open = rows("Open");
    const at = open.findIndex((r) => r.kind === "thread");
    assert.ok(isTarget(open[at - 1]!, { file: 0, line: { side: newSide, line: 40 } }));
    assert.deepEqual(
      open.flatMap((r) => (r.kind === "tail" ? [r.expand] : [])),
      [["down", "up"], ["all"]],
    );
    const keys = open.map(rowKey);
    assert.equal(new Set(keys).size, keys.length);
    assert.ok(rows("Addressed").some((r) => r.kind === "thread"));
    assert.ok(!rows("Resolved").some((r) => r.kind === "thread"));
  }
});

test("a file has an unresolved thread while one is open or addressed", () => {
  assert.equal(hasUnresolved([]), false);
  assert.equal(hasUnresolved([thread("Resolved", 1)]), false);
  assert.equal(hasUnresolved([thread("Resolved", 1), thread("Open", 2)]), true);
  assert.equal(hasUnresolved([thread("Addressed", 1)]), true);
  assert.equal(hasUnresolved([box(newSide, 1)]), false);
});

const drafted: Note = {
  side: newSide,
  line_end: 3,
  row: {
    kind: "pending",
    file: 0,
    pending: {
      entry: { id: 1, patchset: 1, drafted_at: "2026-01-01T00:00:00Z", action: { kind: "Start_thread", value: draftedStart() } },
      start: draftedStart(),
    },
  },
};

function draftedStart(): A.ThreadStart {
  const at = { path: "far.ts", line_start: 3, line_end: 3 };
  return { ...at, side: newSide, quoted: "", body: "why?", anchor: { kind: "Current", value: at } };
}

test("a drafted thread is among a file's unresolved ones, and a resolved thread and the comment box aren't", () => {
  const open = thread("Open", 2);
  const notes = [thread("Resolved", 1), open, drafted, box(newSide, 4)];
  assert.deepEqual(unresolved(notes), [open, drafted]);
  assert.equal(hasUnresolved([drafted]), false);
});

test("a line is as high as the rows it wraps to, and a pair as its longer side", () => {
  const long = parsed("long.ts", textChange(lines("x".repeat(25)), lines("x".repeat(5))));
  const heights = (mode: DiffMode, width: number) =>
    contentRows(long, 0, plain, mode)
      .filter((r) => r.kind !== "hunk")
      .map((r) => rowHeight(r, width) / rowHeight(r, undefined));
  assert.deepEqual(heights("unified", 10), [3, 1]);
  assert.deepEqual(heights("unified", 25), [1, 1]);
  assert.deepEqual(heights("split", 10), [3]);
});

test("a row that isn't lines is as high at any width", () => {
  const others = layout([io], [0], new Set(), () => [...rowsOf("unified", withNotes(box(newSide, 4)))]).rows.filter(
    (r) => r.kind !== "line",
  );
  assert.deepEqual(sketch(others), ["file", "hunk", "composer", "end"]);
  for (const r of others) assert.equal(rowHeight(r, 1), rowHeight(r, undefined));
});

for (const mode of ["unified", "split"] as const) {
  const files = [io, parsed("b.ts", textChange(lines("a", "b"), lines("a", "B")))];
  const keys = (collapsed: ReadonlySet<number>) =>
    layout(files, [0, 1], collapsed, (p, index) => contentRows(p, index, plain, mode)).rows.map((r, i) => [r, rowKey(r, i)] as const);

  test(`no two rows of a ${mode} diff have the same key`, () => {
    const all = keys(new Set()).map(([, key]) => key);
    assert.equal(new Set(all).size, all.length);
  });

  test(`a line of a ${mode} diff keeps its key when a file above collapses`, () => {
    const second = (collapsed: ReadonlySet<number>) =>
      keys(collapsed).flatMap(([r, key]) => ((r.kind === "line" || r.kind === "pair") && r.file === 1 ? [key] : []));
    assert.ok(second(new Set()).length > 0);
    assert.deepEqual(second(new Set([0])), second(new Set()));
  });
}

test("a target line is found by its number on its side", () => {
  const found = (mode: DiffMode, t: Target) => sketch(rowsOf(mode).filter((r) => isTarget(r, t)));
  assert.deepEqual(found("unified", { file: 0, line: { side: oldSide, line: 4 } }), ["4=5"]);
  assert.deepEqual(found("unified", { file: 0, line: { side: newSide, line: 4 } }), ["+4"]);
  assert.deepEqual(found("split", { file: 0, line: { side: newSide, line: 2 } }), ["-2 | +2"]);
  assert.deepEqual(found("unified", { file: 0, line: { side: newSide, line: 90 } }), []);
  assert.deepEqual(found("unified", { file: 1, line: { side: newSide, line: 4 } }), []);
  assert.deepEqual(found("unified", { file: 0 }), []);
});

test("only the target's half of a split row is the target", () => {
  const row = rowsOf("split")[1]!;
  assert.ok(row.kind === "pair");
  const t: Target = { file: 0, line: { side: oldSide, line: 1 } };
  assert.equal(isTargetHalf(row.pair.old, oldSide, 0, t), true);
  assert.equal(isTargetHalf(row.pair.new_, newSide, 0, t), false);
});

test("the lines drawn are those of each side, whatever the mode", () => {
  for (const mode of ["unified", "split"] as const) {
    const drawn = linesDrawn(rowsOf(mode));
    assert.deepEqual([...drawn.Old].sort(), [1, 2, 3, 4]);
    assert.deepEqual([...drawn.New].sort(), [1, 2, 3, 4, 5]);
  }
});

test("the file at the top is the one there, however short", () => {
  const tops = [0, 200, 310, 900];
  assert.equal(fileAt(tops, 200), 1);
  assert.equal(fileAt(tops, 308), 1);
  assert.equal(fileAt(tops, 309.5), 2);
  assert.equal(fileAt(tops, 5000), 3);
});

test("above the diff, the file at the top is the first", () => {
  assert.equal(fileAt([0, 200], -300), 0);
  assert.equal(fileAt([], 0), 0);
});
