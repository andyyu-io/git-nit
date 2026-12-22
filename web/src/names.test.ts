import { test } from "node:test";
import assert from "node:assert/strict";
import type * as A from "./api.ts";
import { lineOffset, nameAt, pieceAt, place, sections, unindented } from "./names.ts";

const at = (path: string, line: number, character = 0): A.Location => ({
  path,
  range: { start: { line, character }, end_: { line, character: character + 1 } },
});

test("a name is the letters, digits and underscores around a character", () => {
  const text = "  let café_2 = x + $el";
  const named = (character: number) => {
    const n = nameAt(text, character);
    return n && text.slice(n.start, n.end);
  };
  assert.equal(named(6), "café_2");
  assert.equal(named(9), "café_2");
  assert.equal(named(11), "café_2");
  assert.equal(named(text.length - 1), "$el");
  for (const character of [0, 5, 12, 13, 17, -1, text.length]) assert.equal(named(character), undefined);
});

test("an offset in a piece of a line is one in the line, and back", () => {
  const pieces = ["let ", "", "a🎈b", " = 1"];
  assert.equal(lineOffset(pieces, { piece: 0, offset: 2 }), 2);
  assert.equal(lineOffset(pieces, { piece: 2, offset: 3 }), 7);
  assert.deepEqual(pieceAt(pieces, 7), { piece: 2, offset: 3 });
  assert.deepEqual(pieceAt(pieces, 4), { piece: 2, offset: 0 });
  assert.throws(() => pieceAt(pieces, 12), /no character 12 in a line of 12/);
});

test("sections leave out what is empty and list each line once, by file", () => {
  const none = { definition: [], declaration: [], implementation: [], references: [] };
  assert.deepEqual(sections(none), []);
  const references = [at("b.ml", 4, 1), at("b.ml", 4, 9), at("a.ml", 0), at("b.ml", 6)];
  assert.deepEqual(sections({ ...none, definition: [at("a.ml", 2)], references }), [
    { title: "Definition", files: [{ path: "a.ml", lines: [3] }] },
    {
      title: "References (4)",
      files: [
        { path: "b.ml", lines: [5, 7] },
        { path: "a.ml", lines: [1] },
      ],
    },
  ]);
});

test("a declaration given as the definition too is only the definition", () => {
  const titles = (declaration: A.Location[]) =>
    sections({ definition: [at("a.mli", 2)], declaration, implementation: [at("c.ml", 1)], references: [] }).map(
      (s) => s.title,
    );
  assert.deepEqual(titles([at("a.mli", 2)]), ["Definition", "Implementations"]);
  assert.deepEqual(titles([at("a.mli", 3)]), ["Definition", "Declaration", "Implementations"]);
});

test("a line loses its indentation and its runs move with it", () => {
  assert.deepEqual(unindented("\t  let x", [[0, 2, 0], [2, 6, 1], [7, 8, 2]]), {
    text: "let x",
    runs: [
      [0, 3, 1],
      [4, 5, 2],
    ],
  });
  assert.deepEqual(unindented("x", [[0, 1, 0]]), { text: "x", runs: [[0, 1, 0]] });
});

test("the panel is above a name only when it doesn't fit below and there is more room above", () => {
  assert.deepEqual(place({ top: 100, bottom: 120 }, 300, 800), { side: "below", maxHeight: 400 });
  assert.deepEqual(place({ top: 700, bottom: 720 }, 60, 800), { side: "below", maxHeight: 68 });
  assert.deepEqual(place({ top: 700, bottom: 720 }, 300, 800), { side: "above", maxHeight: 400 });
  assert.deepEqual(place({ top: 100, bottom: 120 }, 300, 300), { side: "below", maxHeight: 168 });
});
