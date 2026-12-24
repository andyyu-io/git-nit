import { test } from "node:test";
import assert from "node:assert/strict";
import type * as A from "../api.ts";
import {
  excerpt,
  lineOffset,
  linesIn,
  listed,
  markNames,
  moveTo,
  nameAt,
  namesByLine,
  namesOf,
  onlyDefinition,
  pieceAt,
  scrollIntoList,
  scrollToShow,
  sameSymbols,
  sections,
  splitPath,
  withAfter,
  type Answers,
} from "./names.ts";

const range = (line: number, start: number, end: number, endLine = line): A.CodeRange => ({
  start: { line, character: start },
  end_: { line: endLine, character: end },
});

const fileNames = (names: A.KnownName[], { commit = "c", indexed_at = "t" } = {}) =>
  namesByLine(commit, { indexed_at, names });

const known = (range: A.CodeRange, ...symbols: A.SymbolId[]): A.KnownName => ({ range, symbols });

const at = (path: string, line: number, character = 1): A.Location => ({
  path,
  range: range(line, character, character + 1),
});

const elsewhere = { path: "z.ml", line: 1, character: 0 };

test("the name at a character is the innermost the index has there", () => {
  const { lines } = fileNames([
    known(range(1, 3, 6), 1),
    known(range(1, 3, 12), 2),
    known(range(1, 7, 12), 3),
    known(range(2, 1, 4), 1, 2),
  ]);
  const first = lines.get(1)!;
  assert.deepEqual(nameAt(first, 2), { start: 2, end: 5, symbols: [1] });
  assert.deepEqual(nameAt(first, 4), { start: 2, end: 5, symbols: [1] });
  assert.deepEqual(nameAt(first, 5), { start: 2, end: 11, symbols: [2] });
  assert.deepEqual(nameAt(first, 10), { start: 6, end: 11, symbols: [3] });
  assert.equal(nameAt(first, 1), undefined);
  assert.equal(nameAt(first, 11), undefined);
  assert.deepEqual(lines.get(2), [{ start: 0, end: 3, symbols: [1, 2] }]);
  assert.equal(lines.get(3), undefined);
});

test("a name over several lines is on each of them", () => {
  const { lines } = fileNames([known(range(4, 9, 1, 6), 1)]);
  assert.deepEqual([...lines], [
    [4, [{ start: 8, end: Infinity, symbols: [1] }]],
    [5, [{ start: 0, end: Infinity, symbols: [1] }]],
  ]);
});

test("names are of the same thing when they share a symbol", () => {
  const names = fileNames([
    known(range(1, 1, 2), 1),
    known(range(1, 3, 4), 2),
    known(range(1, 5, 6), 1, 3),
    known(range(2, 1, 2), 3),
  ]);
  const starts = (line: number, ...symbols: A.SymbolId[]) =>
    namesOf(names, line, { index: names.index, symbols }).map((n) => n.start);
  assert.deepEqual(starts(1, 1), [0, 4]);
  assert.deepEqual(starts(1, 2, 3), [2, 4]);
  assert.deepEqual(starts(2, 1), []);
  assert.deepEqual(starts(3, 1), []);
});

test("a symbol of another index is another symbol", () => {
  const names = fileNames([known(range(1, 1, 2), 1)]);
  const of = (index: { commit?: string; indexed_at?: string }) => ({ index: fileNames([], index).index, symbols: [1] });
  assert.equal(namesOf(names, 1, of({})).length, 1);
  assert.equal(namesOf(names, 1, of({ indexed_at: "later" })).length, 0);
  assert.equal(namesOf(names, 1, of({ commit: "d" })).length, 0);
  assert.ok(sameSymbols(of({}), of({})));
  assert.ok(!sameSymbols(of({}), of({ indexed_at: "later" })));
  assert.ok(!sameSymbols(of({}), { ...of({}), symbols: [1, 2] }));
  assert.ok(!sameSymbols(of({}), undefined));
  assert.ok(sameSymbols(undefined, undefined));
});

test("an offset in a piece of a line is one in the line, and back", () => {
  const pieces = ["let ", "", "a🎈b", " = 1"];
  assert.equal(lineOffset(pieces, { piece: 0, offset: 2 }), 2);
  assert.equal(lineOffset(pieces, { piece: 2, offset: 3 }), 7);
  assert.deepEqual(pieceAt(pieces, 7), { piece: 2, offset: 3 });
  assert.deepEqual(pieceAt(pieces, 4), { piece: 2, offset: 0 });
  assert.throws(() => pieceAt(pieces, 12), /no character 12 in a line of 12/);
});

const none: Answers = { definition: [], declaration: [], implementation: [], references: [] };

test("sections leave out what is empty and list each line once, by file", () => {
  assert.deepEqual(sections(none, elsewhere), []);
  const references = [at("b.ml", 5, 2), at("b.ml", 5, 10), at("a.ml", 1), at("b.ml", 7)];
  assert.deepEqual(sections({ ...none, definition: [at("a.ml", 3)], references }, elsewhere), [
    {
      kind: "definition",
      count: 1,
      files: [{ path: "a.ml", count: 1, entries: [{ line: 3, names: [{ start: 0, end: 1 }] }] }],
    },
    {
      kind: "references",
      count: 4,
      files: [
        {
          path: "b.ml",
          count: 3,
          entries: [
            { line: 5, names: [{ start: 1, end: 2 }, { start: 9, end: 10 }] },
            { line: 7, names: [{ start: 0, end: 1 }] },
          ],
        },
        { path: "a.ml", count: 1, entries: [{ line: 1, names: [{ start: 0, end: 1 }] }] },
      ],
    },
  ]);
});

test("a declaration given as the definition too is only the definition", () => {
  const kinds = (declaration: A.Location[]) =>
    sections({ ...none, definition: [at("a.mli", 3)], declaration, implementation: [at("c.ml", 2)] }, elsewhere).map(
      (s) => s.kind,
    );
  assert.deepEqual(kinds([at("a.mli", 3)]), ["definition", "implementation"]);
  assert.deepEqual(kinds([at("a.mli", 4)]), ["definition", "declaration", "implementation"]);
});

test("references lead from the definition, and only from there", () => {
  const answers = { ...none, definition: [at("a.ml", 3, 5)], declaration: [at("a.mli", 1)], references: [at("b.ml", 2)] };
  const first = (path: string, line: number, character: number) => sections(answers, { path, line, character })[0]?.kind;
  assert.equal(first("a.ml", 3, 4), "references");
  assert.equal(first("a.ml", 3, 5), "definition");
  assert.equal(first("a.mli", 1, 0), "definition");
  assert.equal(first("b.ml", 2, 0), "definition");
});

test("there is a definition to go to when there is one, somewhere else", () => {
  const one = at("a.ml", 3, 5);
  assert.equal(onlyDefinition([one], elsewhere), one);
  assert.equal(onlyDefinition([one], { path: "a.ml", line: 3, character: 4 }), undefined);
  assert.equal(onlyDefinition([one, at("b.ml", 2)], elsewhere), undefined);
  assert.equal(onlyDefinition([], elsewhere), undefined);
});

test("a path is a name and the directory it is in", () => {
  assert.deepEqual(splitPath("lib/review/core.ml"), { name: "core.ml", dir: "lib/review" });
  assert.deepEqual(splitPath("README.md"), { name: "README.md", dir: "" });
});

test("an excerpt has no indentation, and marks the names", () => {
  assert.deepEqual(excerpt("\t  let x = x", [[0, 2, 0], [2, 6, 1], [7, 8, 2]], [{ start: 7, end: 8 }, { start: 11, end: 12 }]), {
    text: "let x = x",
    segments: [
      { text: "let ", changed: false },
      { text: "x", changed: true },
      { text: " = ", changed: false },
      { text: "x", changed: true },
    ],
    runs: [
      [0, 3, 1],
      [4, 5, 2],
    ],
  });
  const whole = excerpt("a b", [], [{ start: 2, end: Infinity }]);
  assert.deepEqual(whole.segments.map((s) => s.text), ["a ", "b"]);
});

test("an excerpt starts shortly before a name that is far along", () => {
  const text = `  ${"x".repeat(100)}name${"y".repeat(5)}`;
  const e = excerpt(text, [[2, 102, 0], [102, 106, 1]], [{ start: 102, end: 106 }]);
  assert.equal(e.text, `…${"x".repeat(24)}name${"y".repeat(5)}`);
  assert.deepEqual(e.segments.map((s) => s.text), [`…${"x".repeat(24)}`, "name", "yyyyy"]);
  assert.deepEqual(e.runs, [
    [1, 25, 0],
    [25, 29, 1],
  ]);
});

test("a line's names are marked once each, in order, to the end of the line at most", () => {
  const marks = (names: { start: number; end: number }[]) => markNames("let x = x", names);
  assert.deepEqual(marks([{ start: 8, end: 9 }, { start: 4, end: 5 }]), [
    { text: "let ", changed: false },
    { text: "x", changed: true },
    { text: " = ", changed: false },
    { text: "x", changed: true },
  ]);
  assert.deepEqual(marks([{ start: 4, end: 7 }, { start: 6, end: Infinity }]).map((s) => s.text), ["let ", "x =", " x"]);
  assert.deepEqual(marks([]), [{ text: "let x = x", changed: false }]);
});

test("entries are listed in the order they are drawn, once for each section", () => {
  const found = sections({ ...none, definition: [at("a.ml", 3)], references: [at("b.ml", 5), at("a.ml", 3), at("b.ml", 2)] }, elsewhere);
  assert.deepEqual(
    listed(found).map((l) => `${l.path}:${l.entry.line}`),
    ["a.ml:3", "b.ml:5", "b.ml:2", "a.ml:3"],
  );
});

test("keys move through the entries and stop at the ends", () => {
  assert.equal(moveTo("ArrowDown", 0, 3), 1);
  assert.equal(moveTo("ArrowDown", 2, 3), 2);
  assert.equal(moveTo("ArrowUp", 0, 3), 0);
  assert.equal(moveTo("ArrowUp", 2, 3), 1);
  assert.equal(moveTo("Home", 2, 3), 0);
  assert.equal(moveTo("End", 0, 3), 2);
  assert.equal(moveTo("j", 0, 3), undefined);
  assert.equal(moveTo("ArrowDown", 0, 0), undefined);
});

test("the page scrolls to show a peek only as far as it must, and never past its line", () => {
  assert.equal(scrollToShow(100, 500, 800), 0);
  assert.equal(scrollToShow(700, 1084, 800), 284);
  assert.equal(scrollToShow(200, 584, 300), 200);
  assert.equal(scrollToShow(-10, 374, 300), 0);
});

test("a list scrolls only for an entry that is out of it", () => {
  const list = { top: 100, bottom: 300 };
  assert.equal(scrollIntoList({ top: 100, bottom: 124 }, list), 0);
  assert.equal(scrollIntoList({ top: 90, bottom: 114 }, list), -10);
  assert.equal(scrollIntoList({ top: 290, bottom: 314 }, list), 14);
});

test("the lines drawn cover the box and stay within the file", () => {
  assert.deepEqual(linesIn({ top: 0, height: 100 }, 20, 50, 3), { first: 0, end: 8 });
  assert.deepEqual(linesIn({ top: 210, height: 100 }, 20, 50, 3), { first: 7, end: 19 });
  assert.deepEqual(linesIn({ top: 950, height: 100 }, 20, 50, 3), { first: 44, end: 50 });
  assert.deepEqual(linesIn({ top: 9000, height: 100 }, 20, 5, 3), { first: 5, end: 5 });
});

test("a row is added after another", () => {
  assert.deepEqual(withAfter([1, 2, 3], 1, 9), [1, 2, 9, 3]);
  assert.deepEqual(withAfter([1, 2], 1, 9), [1, 2, 9]);
});
