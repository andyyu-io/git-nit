import { test } from "node:test";
import assert from "node:assert/strict";
import { createTwoFilesPatch } from "diff";
import type * as A from "../api";
import { filePath, parse, type ParsedFile } from "../code/diffs.ts";
import { layout, contentRows, newSide, oldSide, rowLines, type DiffMode, type Row, type Span } from "./diff-rows.ts";
import { matchFiles, rowToKeep, samePlaces, type Drawn } from "./same-place.ts";

const version = (path: string, text: string): A.FileVersion => ({ path, blob: text, mode: { kind: "Regular" } });

/** A file changed from one text to another, its texts standing for its blobs. */
function changed(path: string, before: string[], after: string[], old = path): ParsedFile {
  const [from, to] = [before, after].map((ls) => ls.map((l) => `${l}\n`).join("")) as [string, string];
  const patch = createTwoFilesPatch("a", "b", from, to, "", "", { context: 3 });
  const file: A.FileDiff = {
    status: { kind: old === path ? "Modified" : "Renamed" },
    old: version(old, from),
    new_: version(path, to),
    changes: { kind: "Text", value: patch.slice(patch.indexOf("@@")) },
    generated: false,
  };
  return parse({ from_: "0", to_: "1", files: [file] })[0]!;
}

function drawn(files: ParsedFile[], mode: DiffMode = "unified"): Drawn {
  const rows = (p: ParsedFile, i: number) => contentRows(p, i, { expansion: new Map(), notes: [] }, mode);
  return { files, rows: layout(files, files.map((_, i) => i), new Set(), rows).rows };
}

const numbered = Array.from({ length: 40 }, (_, i) => `line ${i + 1}`);
const swap = (n: number, text: string, ls = numbered) => ls.map((l, i) => (i + 1 === n ? text : l));

/** The first row that draws a line with this text. */
const rowOf = (d: Drawn, text: string) => d.rows.findIndex((r) => rowLines(r).some((l) => l.text === text));
const texts = (r: Row | undefined) => r && rowLines(r).map((l) => l.text);

const before = drawn([changed("m.ml", numbered, swap(20, "new 20"))]);
const pushed = ["added a", "added b", ...swap(20, "new 20")];

test("files match by path, or by the path they were renamed from", () => {
  const files = [changed("a", ["1"], ["2"]), changed("b", ["1"], ["2"]), changed("c", ["1"], ["2"])];
  const after = [changed("new", ["1"], ["2"]), changed("a", ["1"], ["3"]), changed("moved", ["1"], ["2"], "b")];
  assert.deepEqual(matchFiles(files, after), [1, 2, undefined]);
  assert.deepEqual(after.map((p) => filePath(p.file)), ["new", "a", "moved"]);
});

for (const mode of ["unified", "split"] as const)
  test(`a line is found below lines and files added above it, ${mode}`, () => {
    const was = drawn([...before.files], mode);
    const now = drawn([changed("a.ml", ["1"], ["2"]), changed("m.ml", numbered, pushed)], mode);
    const places = samePlaces(was, now);
    assert.equal(places.row(rowOf(was, "new 20")), rowOf(now, "new 20"));
    assert.equal(places.row(rowOf(was, "line 22")), rowOf(now, "line 22"));
    assert.equal(places.row(0), now.rows.findIndex((r) => r.kind === "file" && r.index === 1));
  });

test("a line that is gone keeps the first row on screen that isn't", () => {
  const now = drawn([changed("m.ml", numbered, swap(20, "newer 20"))]);
  const { row } = samePlaces(before, now);
  const first = rowOf(before, "new 20");
  assert.equal(row(first), undefined);
  const kept = rowToKeep(before.rows.length, { first, last: first + 2 }, row);
  assert.equal(kept?.was, first + 1);
  assert.deepEqual(texts(now.rows[kept.now]), ["line 21"]);
});

test("the row kept is the nearest above when none on screen is left, then below", () => {
  const only = (...there: number[]) => (i: number) => (there.includes(i) ? i + 10 : undefined);
  assert.deepEqual(rowToKeep(9, { first: 3, last: 5 }, only(0, 2, 6)), { was: 2, now: 12 });
  assert.deepEqual(rowToKeep(9, { first: 3, last: 5 }, only(6, 8)), { was: 6, now: 16 });
  assert.equal(rowToKeep(9, { first: 3, last: 5 }, only()), undefined);
});

test("lines picked for a comment move with their text", () => {
  const now = drawn([changed("a.ml", ["1"], ["2"]), changed("m.ml", numbered, pushed)]);
  const { span } = samePlaces(before, now);
  const on = (side: Span["side"], first: number, last: number): Span => ({ file: 0, side, first, last });
  assert.deepEqual(span(on(newSide, 20, 22)), { file: 1, side: newSide, first: 22, last: 24 });
  assert.deepEqual(span(on(oldSide, 20, 20)), { file: 1, side: oldSide, first: 20, last: 20 });
});

test("a picked line that is gone moves to the nearest left, and one whose file is gone nowhere", () => {
  const picked: Span = { file: 0, side: newSide, first: 20, last: 20 };
  const rewritten = drawn([changed("m.ml", numbered, swap(20, "newer 20"))]);
  assert.deepEqual(samePlaces(before, rewritten).span(picked), { ...picked, first: 21, last: 21 });
  assert.equal(samePlaces(before, drawn([])).span(picked), undefined);
});

test("lines picked in a collapsed file move as they do in an open one", () => {
  const shut = (files: ParsedFile[]): Drawn => ({
    files,
    rows: layout(files, files.map((_, i) => i), new Set(files.map((_, i) => i)), () => []).rows,
  });
  const picked: Span = { file: 0, side: newSide, first: 20, last: 20 };
  assert.deepEqual(samePlaces(shut([...before.files]), shut([...before.files])).span(picked), picked);
  const now = drawn([changed("m.ml", numbered, pushed)]);
  assert.deepEqual(samePlaces(shut([...before.files]), now).span(picked), { ...picked, first: 22, last: 22 });
});

test("a line kept in a file is found, unless too much of the rest is rewritten to look for it", () => {
  const around = (word: string, n: number) => ["kept", ...Array.from({ length: n }, (_, i) => `${word} ${i}`)];
  const find = (n: number) => {
    const was = drawn([changed("m.ml", [], around("old", n))]);
    const now = drawn([changed("m.ml", [], [...around("new", n).slice(1), "kept"])]);
    return samePlaces(was, now).row(rowOf(was, "kept")) === rowOf(now, "kept");
  };
  assert.equal(find(10), true);
  assert.equal(find(10_000), false);
});
