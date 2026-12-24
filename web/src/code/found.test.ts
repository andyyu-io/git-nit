import { test } from "node:test";
import assert from "node:assert/strict";
import type * as A from "../api.ts";
import { listed, moveTo, onlyDefinition, sections, splitPath, type Answers } from "./found.ts";

const range = (line: number, start: number, end: number, endLine = line): A.CodeRange => ({
  start: { line, character: start },
  end_: { line: endLine, character: end },
});

const at = (path: string, line: number, character = 1): A.Location => ({
  path,
  range: range(line, character, character + 1),
});

const elsewhere = { path: "z.ml", line: 1, character: 0 };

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
