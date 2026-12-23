import type { Range } from "web-tree-sitter";
import type { PatternPrecedence } from "../lib/filetype.ts";
import type { CaptureName, Highlights, Run } from "./highlight.ts";

/* How the layers of a text combine: the text's own language and the languages
   injected into it, each parsed over some ranges of the text. Pure, so it can
   be tested without the grammars. */

/** A capture of a layer, in UTF-16 units of the whole text: [start, end). depth
    is how deep its layer is: 0 for the text's language, 1 for a language
    injected into it, and so on. pattern is the index in its layer's query of
    the pattern that captured it, and patternPrecedence which of its layer's
    patterns counts where two capture the same node. */
export type Span = {
  start: number;
  end: number;
  name: CaptureName;
  depth: number;
  pattern: number;
  patternPrecedence: PatternPrecedence;
};

/** What of the text a layer covers: all of it (the text's own language), or
    ranges in order that don't overlap (an injected language). */
export type Extent = { kind: "whole" } | { kind: "ranges"; ranges: Range[] };

/** The parts of a node's range outside its children's ranges, which an
    injection parses unless it includes the children. children are in order,
    as a node gives them. */
export function withoutChildren(node: Range, children: Range[]): Range[] {
  const out: Range[] = [];
  let from = { index: node.startIndex, position: node.startPosition };
  for (const c of children) {
    if (c.startIndex > from.index)
      out.push({ startIndex: from.index, startPosition: from.position, endIndex: c.startIndex, endPosition: c.startPosition });
    if (c.endIndex > from.index) from = { index: c.endIndex, position: c.endPosition };
  }
  if (node.endIndex > from.index)
    out.push({ startIndex: from.index, startPosition: from.position, endIndex: node.endIndex, endPosition: node.endPosition });
  return out;
}

/** The ranges, in order, that overlap [start, end). */
function overlapping(ranges: Range[], start: number, end: number): Range[] {
  let lo = 0;
  let hi = ranges.length;
  while (lo < hi) {
    const mid = (lo + hi) >> 1;
    if (ranges[mid]!.endIndex <= start) lo = mid + 1;
    else hi = mid;
  }
  const out: Range[] = [];
  for (let i = lo; i < ranges.length && ranges[i]!.startIndex < end; i++) out.push(ranges[i]!);
  return out;
}

/** The non-empty parts of a range inside an extent: a nested injection
    parses only what its parent layer covers. */
export function clipRange(r: Range, extent: Extent): Range[] {
  switch (extent.kind) {
    case "whole":
      return r.endIndex > r.startIndex ? [r] : [];
    case "ranges":
      return overlapping(extent.ranges, r.startIndex, r.endIndex)
        .map((w) => ({
          startIndex: Math.max(w.startIndex, r.startIndex),
          startPosition: w.startIndex > r.startIndex ? w.startPosition : r.startPosition,
          endIndex: Math.min(w.endIndex, r.endIndex),
          endPosition: w.endIndex < r.endIndex ? w.endPosition : r.endPosition,
        }))
        .filter((c) => c.endIndex > c.startIndex);
  }
}

/** The non-empty parts of a span inside an extent: a node of an injected
    layer can span text its layer doesn't cover, such as a block quote's >
    between the lines of a fenced block. */
export function clipSpan(span: Span, extent: Extent): Span[] {
  switch (extent.kind) {
    case "whole":
      return span.end > span.start ? [span] : [];
    case "ranges":
      return overlapping(extent.ranges, span.start, span.end)
        .map((w) => ({ ...span, start: Math.max(w.startIndex, span.start), end: Math.min(w.endIndex, span.end) }))
        .filter((c) => c.end > c.start);
  }
}

/** What owns a character of the text so far. */
type Owner = { size: number; pattern: number };

/** Whether a span beats an owner of its layer that came before it: a smaller
    node, or for the same size an earlier or a later pattern, as its language's
    pattern precedence says. It compares pattern indexes, so it holds in
    whatever order spans arrive. Captures of one pattern keep their written
    order, the first winning. */
function beats(s: Span, size: number, owner: Owner): boolean {
  if (size !== owner.size) return size < owner.size;
  switch (s.patternPrecedence) {
    case "first":
      return s.pattern < owner.pattern;
    case "last":
      return s.pattern > owner.pattern;
  }
}

/** The spans as runs on each line. Where spans overlap, a deeper layer's
    wins, then the smaller, then the one its layer's language says: within a
    layer, the innermost node, or for one node the first or the last pattern of
    the query. */
export function toHighlights(text: string, spans: Iterable<Span>): Highlights {
  const owner = new Int32Array(text.length).fill(-1);
  const ownerDepth = new Int32Array(text.length);
  const ownerSize = new Int32Array(text.length);
  const ownerPattern = new Int32Array(text.length);
  const names: CaptureName[] = [];
  const nameIds = new Map<CaptureName, number>();
  for (const s of spans) {
    let id = nameIds.get(s.name);
    if (id === undefined) {
      id = names.length;
      names.push(s.name);
      nameIds.set(s.name, id);
    }
    const end = Math.min(s.end, text.length);
    const size = s.end - s.start;
    for (let i = s.start; i < end; i++) {
      if (owner[i] === -1 || s.depth > ownerDepth[i]! || (s.depth === ownerDepth[i] && beats(s, size, { size: ownerSize[i]!, pattern: ownerPattern[i]! }))) {
        owner[i] = id;
        ownerDepth[i] = s.depth;
        ownerSize[i] = size;
        ownerPattern[i] = s.pattern;
      }
    }
  }
  const lines: Run[][] = [];
  let lineStart = 0;
  let runs: Run[] = [];
  for (let i = 0; i <= text.length; i++) {
    if (i === text.length || text[i] === "\n") {
      lines.push(runs);
      runs = [];
      lineStart = i + 1;
      continue;
    }
    const id = owner[i]!;
    if (id === -1) continue;
    const col = i - lineStart;
    const last = runs[runs.length - 1];
    if (last && last[2] === id && last[1] === col) last[1] = col + 1;
    else runs.push([col, col + 1, id]);
  }
  return { names, lines };
}
