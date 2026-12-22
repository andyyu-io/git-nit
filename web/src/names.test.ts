import { test } from "node:test";
import assert from "node:assert/strict";
import type * as A from "./api.ts";
import {
  excerpt,
  lineOffset,
  linesIn,
  listed,
  markNames,
  moveTo,
  nameAt,
  namesByLine,
  onlyDefinition,
  pieceAt,
  scrollIntoList,
  scrollToShow,
  sections,
  splitPath,
  withAfter,
  type Answers,
} from "./names.ts";

const range = (line: number, start: number, end: number, endLine = line): A.CodeRange => ({
  start: { line, character: start },
  end_: { line: endLine, character: end },
});

const at = (path: string, line: number, character = 0): A.Location => ({
  path,
  range: range(line, character, character + 1),
});

const elsewhere = { path: "z.ml", line: 1, character: 0 };

test("the name at a character is the innermost the index has there", () => {
  const names = namesByLine([range(0, 2, 5), range(0, 2, 11), range(0, 6, 11), range(1, 0, 3)]);
  const first = names.get(1)!;
  assert.deepEqual(nameAt(first, 2), { start: 2, end: 5 });
  assert.deepEqual(nameAt(first, 4), { start: 2, end: 5 });
  assert.deepEqual(nameAt(first, 5), { start: 2, end: 11 });
  assert.deepEqual(nameAt(first, 10), { start: 6, end: 11 });
  assert.equal(nameAt(first, 1), undefined);
  assert.equal(nameAt(first, 11), undefined);
  assert.deepEqual(names.get(2), [{ start: 0, end: 3 }]);
  assert.equal(names.get(3), undefined);
});

test("a name over several lines is on each of them", () => {
  const names = namesByLine([range(3, 8, 0, 5)]);
  assert.deepEqual([...names], [
    [4, [{ start: 8, end: Infinity }]],
    [5, [{ start: 0, end: Infinity }]],
  ]);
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
  const references = [at("b.ml", 4, 1), at("b.ml", 4, 9), at("a.ml", 0), at("b.ml", 6)];
  assert.deepEqual(sections({ ...none, definition: [at("a.ml", 2)], references }, elsewhere), [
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
    sections({ ...none, definition: [at("a.mli", 2)], declaration, implementation: [at("c.ml", 1)] }, elsewhere).map(
      (s) => s.kind,
    );
  assert.deepEqual(kinds([at("a.mli", 2)]), ["definition", "implementation"]);
  assert.deepEqual(kinds([at("a.mli", 3)]), ["definition", "declaration", "implementation"]);
});

test("references lead from the definition, and only from there", () => {
  const answers = { ...none, definition: [at("a.ml", 2, 4)], declaration: [at("a.mli", 0)], references: [at("b.ml", 1)] };
  const first = (path: string, line: number, character: number) => sections(answers, { path, line, character })[0]?.kind;
  assert.equal(first("a.ml", 3, 4), "references");
  assert.equal(first("a.ml", 3, 5), "definition");
  assert.equal(first("a.mli", 1, 0), "definition");
  assert.equal(first("b.ml", 2, 0), "definition");
});

test("there is a definition to go to when there is one, somewhere else", () => {
  const one = at("a.ml", 2, 4);
  assert.equal(onlyDefinition([one], elsewhere), one);
  assert.equal(onlyDefinition([one], { path: "a.ml", line: 3, character: 4 }), undefined);
  assert.equal(onlyDefinition([one, at("b.ml", 1)], elsewhere), undefined);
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
  const found = sections({ ...none, definition: [at("a.ml", 2)], references: [at("b.ml", 4), at("a.ml", 2), at("b.ml", 1)] }, elsewhere);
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
