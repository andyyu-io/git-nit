import { test } from "node:test";
import assert from "node:assert/strict";
import type * as A from "../api.ts";
import { lineOffset, nameAt, namesByLine, namesOf, pieceAt, sameSymbols } from "./names.ts";

const range = (line: number, start: number, end: number, endLine = line): A.CodeRange => ({
  start: { line, character: start },
  end_: { line: endLine, character: end },
});

const fileNames = (names: A.KnownName[], { commit = "c", indexed_at = "t" } = {}) =>
  namesByLine(commit, { indexed_at, names });

const known = (range: A.CodeRange, ...symbols: A.SymbolId[]): A.KnownName => ({ range, symbols });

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
