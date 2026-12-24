import type * as A from "../api";
import type { Segment } from "./diffs.ts";
import type { Run } from "../highlight/highlight.ts";

/* What showing where a name is used works out apart from the page. */

/** Where a name is in a line's text, in UTF-16 units: [start, end). */
export type Name = { start: number; end: number };

/** A line of a file at a commit, by number from 1. */
export type Spot = { commit: A.Oid; path: string; line: number };

/** What is asked about: a character of a line, by its offset in the text. */
export type Asked = { spot: Spot; character: number };

/** Where that is, as the server counts: from 1. */
export const positionOf = ({ spot, character }: Asked): A.CodePosition => ({ line: spot.line, character: character + 1 });

/** Which index a symbol's number is from: another one gives it to another symbol. */
type IndexKey = { commit: A.Oid; indexedAt: A.Time };

/** A name the index has, and what it is a name of. */
export type KnownName = Name & { symbols: readonly A.SymbolId[] };

/** The names on each line of a file, by the line's number from 1. */
export type FileNames = { index: IndexKey; lines: ReadonlyMap<number, readonly KnownName[]> };

/** What a name is a name of, in any file read from the same index. */
export type Symbols = { index: IndexKey; symbols: readonly A.SymbolId[] };

/** The part of each line a range has; one that goes on to the next line has no end on this one. */
function lineParts(r: A.CodeRange): { line: number; name: Name }[] {
  const parts = [];
  for (let line = r.start.line; line <= r.end_.line; line++) {
    const start = line === r.start.line ? r.start.character - 1 : 0;
    const end = line === r.end_.line ? r.end_.character - 1 : Infinity;
    if (start < end) parts.push({ line, name: { start, end } });
  }
  return parts;
}

export function namesByLine(commit: A.Oid, { indexed_at, names }: A.FileNames): FileNames {
  const lines = new Map<number, KnownName[]>();
  for (const { range, symbols } of names) {
    for (const { line, name } of lineParts(range)) {
      const known = { ...name, symbols };
      const others = lines.get(line);
      if (others) others.push(known);
      else lines.set(line, [known]);
    }
  }
  return { index: { commit, indexedAt: indexed_at }, lines };
}

const sameIndex = (a: IndexKey, b: IndexKey) => a.commit === b.commit && a.indexedAt === b.indexedAt;

export const sameSymbols = (a: Symbols | undefined, b: Symbols | undefined): boolean =>
  a === b ||
  (a !== undefined &&
    b !== undefined &&
    sameIndex(a.index, b.index) &&
    a.symbols.length === b.symbols.length &&
    a.symbols.every((s, i) => s === b.symbols[i]));

/** The names on a line that share a symbol with a name. */
export const namesOf = ({ index, lines }: FileNames, line: number, of: Symbols): readonly KnownName[] =>
  sameIndex(index, of.index)
    ? (lines.get(line) ?? []).filter((n) => n.symbols.some((s) => of.symbols.includes(s)))
    : [];

const holds = (n: Name, character: number) => n.start <= character && character < n.end;

/** The name a line's character is in: the innermost, as a name can be in a wider one. */
export function nameAt<N extends Name>(names: readonly N[], character: number): N | undefined {
  const around = names.filter((n) => holds(n, character));
  return around.reduce<N | undefined>((a, b) => (a && a.end - a.start <= b.end - b.start ? a : b), undefined);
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

/** A line where a name is found, by number from 1, and every place it is there. */
export type Entry = { line: number; names: Name[] };

/** The lines of a file, each once. */
export type FileEntries = { path: string; count: number; entries: Entry[] };

export type SectionKind = "definition" | "declaration" | "implementation" | "references";

/** What one question found: how many places, and the lines they are on. */
export type Section = { kind: SectionKind; count: number; files: FileEntries[] };

/** A place in a file: a line, from 1, and an offset in its text. */
export type Place = { path: string; line: number; character: number };

/** The part of a range on the line it starts on. */
const startPart = ({ start, end_ }: A.CodeRange): Name => ({
  start: start.character - 1,
  end: end_.line === start.line ? end_.character - 1 : Infinity,
});

/** Whether a name that was found is the one at a place. */
export const isAt = (l: A.Location, at: Place) =>
  l.path === at.path && l.range.start.line === at.line && holds(startPart(l.range), at.character);

function byLine(locations: readonly A.Location[]): Entry[] {
  const lines = new Map<number, Entry>();
  for (const { range } of locations) {
    const { line } = range.start;
    const entry = lines.get(line) ?? { line, names: [] };
    entry.names.push(startPart(range));
    lines.set(line, entry);
  }
  return [...lines.values()];
}

function byFile(locations: readonly A.Location[]): FileEntries[] {
  const files = new Map<string, A.Location[]>();
  for (const l of locations) files.set(l.path, [...(files.get(l.path) ?? []), l]);
  return [...files].map(([path, ls]) => ({ path, count: ls.length, entries: byLine(ls) }));
}

const sameStart = (a: A.Location, b: A.Location) =>
  a.path === b.path &&
  a.range.start.line === b.range.start.line &&
  a.range.start.character === b.range.start.character;

/** The sections that have something in them, for the name at a place. The
    references come first when that is the definition. A declaration that is
    also given as the definition is listed once, as the definition. */
export function sections(a: Answers, at: Place): Section[] {
  const declaration = a.declaration.filter((d) => !a.definition.some((o) => sameStart(o, d)));
  const all: Record<SectionKind, readonly A.Location[]> = { ...a, declaration };
  const order: SectionKind[] = a.definition.some((d) => isAt(d, at))
    ? ["references", "definition", "declaration", "implementation"]
    : ["definition", "declaration", "implementation", "references"];
  return order
    .filter((kind) => all[kind].length > 0)
    .map((kind) => ({ kind, count: all[kind].length, files: byFile(all[kind]) }));
}

/** Where going to the definition of the name at a place goes: nowhere from the
    definition itself, or when there isn't exactly one. */
export function onlyDefinition(definitions: readonly A.Location[], at: Place): A.Location | undefined {
  const [first, ...others] = definitions;
  return first && others.length === 0 && !isAt(first, at) ? first : undefined;
}

/** A file's name, and the directory it is in, empty at the root. */
export function splitPath(path: string): { name: string; dir: string } {
  const slash = path.lastIndexOf("/");
  return { name: path.slice(slash + 1), dir: path.slice(0, Math.max(0, slash)) };
}

/** A line as a list shows it: its text cut into names and what is between them, and its runs. */
export type Excerpt = { segments: Segment[]; text: string; runs: Run[] };

/** The furthest from the start of an excerpt its first name may end, and how much comes before it if it would. */
const nameWithin = 80;
const before = 24;

/** A line without its indentation, or without all but a little of what is
    before its first name if that is far along. */
export function excerpt(text: string, runs: readonly Run[], names: readonly Name[]): Excerpt {
  const indent = text.length - text.trimStart().length;
  const first = names[0];
  const far = first !== undefined && first.end !== Infinity && first.end - indent > nameWithin;
  const by = far ? Math.max(indent, first.start - before) : indent;
  const lead = far ? "…" : "";
  const moved = (n: number) => Math.min(Math.max(n - by, 0) + lead.length, lead.length + text.length - by);
  const shown = lead + text.slice(by);
  return {
    segments: markNames(
      shown,
      names.map((n) => ({ start: moved(n.start), end: moved(n.end) })),
    ),
    text: shown,
    runs: runs.filter(([, end]) => end > by).map(([start, end, c]): Run => [moved(start), moved(end), c]),
  };
}

/** A line cut into the names on it, marked, and what is between them. */
export function markNames(text: string, names: readonly Name[]): Segment[] {
  const segments: Segment[] = [];
  let at = 0;
  for (const { start, end } of [...names].sort((a, b) => a.start - b.start)) {
    const from = Math.max(at, start);
    if (end <= from) continue;
    segments.push({ text: text.slice(at, from), changed: false }, { text: text.slice(from, end), changed: true });
    at = Math.min(end, text.length);
  }
  segments.push({ text: text.slice(at), changed: false });
  return segments.filter((s) => s.text !== "");
}

/** An entry of a list, and the file it is in. */
export type Listed = { path: string; entry: Entry };

/** Every entry of a list, in the order it is drawn. */
export const listed = (found: readonly Section[]): Listed[] =>
  found.flatMap((s) => s.files.flatMap(({ path, entries }) => entries.map((entry) => ({ path, entry }))));

/** The entry, of `count`, that a key moves to from the one at `at`; undefined if the key doesn't move. */
export function moveTo(key: string, at: number, count: number): number | undefined {
  if (count === 0) return undefined;
  switch (key) {
    case "ArrowDown":
      return Math.min(at + 1, count - 1);
    case "ArrowUp":
      return Math.max(at - 1, 0);
    case "Home":
      return 0;
    case "End":
      return count - 1;
    default:
      return undefined;
  }
}

/** How tall a peek is, in px: always the same, so that nothing in it moves the code around it. */
export const peekHeight = 360;

/** How far to scroll down, in px, to show all of a peek, or as much as fits
    with the line it is under still in the window. Both are from the window's top. */
export const scrollToShow = (lineTop: number, peekBottom: number, windowHeight: number): number =>
  Math.max(0, Math.min(peekBottom - windowHeight, lineTop));

/** How far to scroll a list, in px, to show an entry that is under its
    headings or past its end. All are from the window's top. */
export function scrollIntoList(entry: { top: number; bottom: number }, list: { top: number; bottom: number }): number {
  if (entry.top < list.top) return entry.top - list.top;
  return Math.max(0, entry.bottom - list.bottom);
}

/** The first line drawn, from 0, and the one after the last, of lines of one
    height scrolled to `top` in a box, with `spare` more each way. */
export function linesIn(
  { top, height }: { top: number; height: number },
  lineHeight: number,
  count: number,
  spare: number,
): { first: number; end: number } {
  const first = Math.max(0, Math.min(count, Math.floor(top / lineHeight) - spare));
  return { first, end: Math.min(count, Math.ceil((top + height) / lineHeight) + spare) };
}

/** Rows with one more after the row at `index`. */
export const withAfter = <Row>(rows: readonly Row[], index: number, row: Row): Row[] => [
  ...rows.slice(0, index + 1),
  row,
  ...rows.slice(index + 1),
];
