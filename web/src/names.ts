import type * as A from "./api";
import type { Run } from "./highlight.ts";

/* What the panel of a name's uses works out apart from the page. */

/** Where a name is in a line's text, in UTF-16 units: [start, end). */
export type Name = { start: number; end: number };

const inName = /[\p{L}\p{M}\p{N}_$]/u;

/** The name around a character of a line; undefined if the character isn't part of one. */
export function nameAt(text: string, character: number): Name | undefined {
  const named = (i: number) => i >= 0 && i < text.length && inName.test(text[i]!);
  if (!named(character)) return undefined;
  let start = character;
  let end = character + 1;
  while (named(start - 1)) start--;
  while (named(end)) end++;
  return { start, end };
}

/** A place in one of the pieces of text a line is drawn as. */
export type PiecePlace = { piece: number; offset: number };

/** The offset in a line of a place in one of its pieces. */
export const lineOffset = (pieces: readonly string[], at: PiecePlace): number =>
  pieces.slice(0, at.piece).reduce((n, p) => n + p.length, at.offset);

/** The piece that holds a line's character. */
export function pieceAt(pieces: readonly string[], character: number): PiecePlace {
  let offset = character;
  for (let piece = 0; piece < pieces.length; piece++) {
    const length = pieces[piece]!.length;
    if (offset < length) return { piece, offset };
    offset -= length;
  }
  throw new Error(`no character ${character} in a line of ${character - offset}`);
}

/** What the server answered about a name. */
export type Answers = Record<"definition" | "declaration" | "implementation" | "references", readonly A.Location[]>;

/** Lines of a file, each once, by number from 1. */
export type FileLines = { path: string; lines: number[] };

export type Section = { title: string; files: FileLines[] };

function byFile(locations: readonly A.Location[]): FileLines[] {
  const files = new Map<string, Set<number>>();
  for (const l of locations) {
    const lines = files.get(l.path) ?? new Set();
    files.set(l.path, lines.add(l.range.start.line + 1));
  }
  return [...files].map(([path, lines]) => ({ path, lines: [...lines] }));
}

const sameStart = (a: A.Location, b: A.Location) =>
  a.path === b.path &&
  a.range.start.line === b.range.start.line &&
  a.range.start.character === b.range.start.character;

/** The sections of the panel that have something in them. A declaration that is
    also given as the definition is listed once, as the definition. */
export function sections(a: Answers): Section[] {
  const declaration = a.declaration.filter((d) => !a.definition.some((o) => sameStart(o, d)));
  return [
    { title: "Definition", locations: a.definition },
    { title: "Declaration", locations: declaration },
    { title: "Implementations", locations: a.implementation },
    { title: `References (${a.references.length})`, locations: a.references },
  ]
    .filter((s) => s.locations.length > 0)
    .map((s) => ({ title: s.title, files: byFile(s.locations) }));
}

/** A line without its indentation, and its runs moved to match. */
export function unindented(text: string, runs: readonly Run[]): { text: string; runs: Run[] } {
  const by = text.length - text.trimStart().length;
  return {
    text: text.slice(by),
    runs: runs.filter(([, end]) => end > by).map(([start, end, c]): Run => [Math.max(0, start - by), end - by, c]),
  };
}

/** Which side of the name the panel is on, and how tall it may be. */
export type Placement = { side: "below" | "above"; maxHeight: number };

/** The most the panel is tall, in px. */
export const panelHeight = 400;

/** The space left between the panel and the window's edge, in px. */
const edge = 12;

/** Puts a panel below a name if it fits there or there is no more room above,
    else above. The name's top and bottom are from the top of the window. */
export function place(name: { top: number; bottom: number }, height: number, windowHeight: number): Placement {
  const below = windowHeight - name.bottom - edge;
  const above = name.top - edge;
  return height <= below || below >= above
    ? { side: "below", maxHeight: Math.min(panelHeight, below) }
    : { side: "above", maxHeight: Math.min(panelHeight, above) };
}
