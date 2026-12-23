import { test } from "node:test";
import assert from "node:assert/strict";
import type { Range } from "web-tree-sitter";
import type { PatternPrecedence } from "../lib/filetype.ts";
import { clipRange, clipSpan, toHighlights, withoutChildren, type Extent, type Span } from "./layers.ts";

/** A range on one line, where the column is the index. */
const r = (start: number, end: number): Range => ({
  startIndex: start,
  endIndex: end,
  startPosition: { row: 0, column: start },
  endPosition: { row: 0, column: end },
});
const ranges = (...rs: [number, number][]): Extent => ({ kind: "ranges", ranges: rs.map(([s, e]) => r(s, e)) });
const span = (
  start: number,
  end: number,
  name: string,
  depth = 0,
  pattern = 0,
  patternPrecedence: PatternPrecedence = "first",
): Span => ({ start, end, name, depth, pattern, patternPrecedence });
/** A span of the text's own layer, in a language whose first pattern counts. */
const first = (start: number, end: number, name: string, pattern: number) => span(start, end, name, 0, pattern, "first");
/** A span of the text's own layer, in a language whose last pattern counts. */
const last = (start: number, end: number, name: string, pattern: number) => span(start, end, name, 0, pattern, "last");

/** Each run of a line as name@start-end. */
const draw = (text: string, spans: Span[]) => {
  const h = toHighlights(text, spans);
  return h.lines.map((runs) => runs.map(([s, e, id]) => `${h.names[id]}@${s}-${e}`).join(" "));
};

test("an injection without its children parses the gaps between them", () => {
  assert.deepEqual(withoutChildren(r(0, 10), [r(2, 4), r(6, 7)]), [r(0, 2), r(4, 6), r(7, 10)]);
});

test("children at the edges leave nothing there", () => {
  assert.deepEqual(withoutChildren(r(0, 10), [r(0, 3), r(8, 10)]), [r(3, 8)]);
  assert.deepEqual(withoutChildren(r(0, 4), [r(0, 4)]), []);
});

test("a nested injection parses only what its parent layer covers", () => {
  assert.deepEqual(clipRange(r(2, 12), ranges([0, 4], [6, 8], [10, 20])), [r(2, 4), r(6, 8), r(10, 12)]);
  assert.deepEqual(clipRange(r(4, 6), ranges([0, 4], [6, 8])), []);
  assert.deepEqual(clipRange(r(2, 5), { kind: "whole" }), [r(2, 5)]);
});

test("an injected node's captures are cut to its layer's ranges", () => {
  assert.deepEqual(clipSpan(span(1, 9, "comment", 1), ranges([0, 3], [5, 20])), [
    span(1, 3, "comment", 1),
    span(5, 9, "comment", 1),
  ]);
});

test("within a layer the innermost capture wins", () => {
  assert.deepEqual(draw("abcdef", [span(0, 6, "string"), span(2, 4, "escape")]), ["string@0-2 escape@2-4 string@4-6"]);
});

test("for one node the first capture wins", () => {
  assert.deepEqual(draw("abc", [span(0, 3, "function", 0, 0), span(0, 3, "variable", 0, 1)]), ["function@0-3"]);
});

test("where the first pattern counts, it wins even when its span arrives last", () => {
  assert.deepEqual(draw("abc", [first(0, 3, "variable", 1), first(0, 3, "function", 0)]), ["function@0-3"]);
});

test("where the first pattern counts, two captures of one pattern keep their order, the first winning", () => {
  assert.deepEqual(draw("abc", [first(0, 3, "comment", 2), first(0, 3, "spell", 2)]), ["comment@0-3"]);
});

test("where the first pattern counts, the innermost still does, in whatever order spans arrive", () => {
  const spans = [first(0, 6, "comment", 2), first(2, 4, "escape", 1), first(0, 6, "string", 0)];
  assert.deepEqual(draw("abcdef", spans), ["string@0-2 escape@2-4 string@4-6"]);
});

test("for one node the last pattern wins where the language says so", () => {
  assert.deepEqual(draw("abc", [last(0, 3, "variable", 0), last(0, 3, "keyword", 1)]), ["keyword@0-3"]);
});

test("where the last pattern counts, it wins even when its span arrives first", () => {
  assert.deepEqual(draw("abc", [last(0, 3, "keyword", 1), last(0, 3, "variable", 0)]), ["keyword@0-3"]);
});

test("where the last pattern wins, two captures of one pattern keep their order, the first winning", () => {
  assert.deepEqual(draw("abc", [last(0, 3, "comment", 2), last(0, 3, "spell", 2)]), ["comment@0-3"]);
});

test("where the last pattern wins, the innermost still does", () => {
  const spans = [last(0, 6, "string", 0), last(2, 4, "escape", 1), last(0, 6, "comment", 2)];
  assert.deepEqual(draw("abcdef", spans), ["comment@0-2 escape@2-4 comment@4-6"]);
});

test("an injected layer wins over its parent, even where the parent's capture is smaller", () => {
  const text = "```\nlet x\n```";
  const spans = [span(0, 13, "text.literal"), span(4, 9, "none"), span(4, 7, "keyword.x", 1), span(6, 7, "small")];
  assert.deepEqual(draw(text, spans), ["text.literal@0-3", "keyword.x@0-3 none@3-5", "text.literal@0-3"]);
});

test("where no injected capture is, the parent's shows", () => {
  const spans = [span(0, 10, "text.title"), span(3, 5, "text.strong", 1)];
  assert.deepEqual(draw("# a **b** c", spans), ["text.title@0-3 text.strong@3-5 text.title@5-10"]);
});
