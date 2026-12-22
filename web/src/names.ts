import type * as A from "./api";
import type { Segment } from "./diffs.ts";
import type { Run } from "./highlight.ts";

/* What the panel of a name's uses works out apart from the page. */

/** Where a name is in a line's text, in UTF-16 units: [start, end). */
export type Name = { start: number; end: number };

/** A line of a file at a commit, by number from 1. */
export type Spot = { commit: A.Oid; path: string; line: number };

/** The names on each line of a file, by the line's number from 1. */
export type FileNames = ReadonlyMap<number, readonly Name[]>;

/** The part of each line a range has; one that goes on to the next line has no end on this one. */
function lineParts(r: A.CodeRange): { line: number; name: Name }[] {
  const parts = [];
  for (let line = r.start.line; line <= r.end_.line; line++) {
    const start = line === r.start.line ? r.start.character : 0;
    const end = line === r.end_.line ? r.end_.character : Infinity;
    if (start < end) parts.push({ line: line + 1, name: { start, end } });
  }
  return parts;
}

export function namesByLine(ranges: readonly A.CodeRange[]): FileNames {
  const lines = new Map<number, Name[]>();
  for (const { line, name } of ranges.flatMap(lineParts)) {
    const names = lines.get(line);
    if (names) names.push(name);
    else lines.set(line, [name]);
  }
  return lines;
}

const holds = (n: Name, character: number) => n.start <= character && character < n.end;

/** The name a line's character is in: the innermost, as a name can be in a wider one. */
export function nameAt(names: readonly Name[], character: number): Name | undefined {
  const around = names.filter((n) => holds(n, character));
  return around.reduce<Name | undefined>((a, b) => (a && a.end - a.start <= b.end - b.start ? a : b), undefined);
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

/** A place in a file. */
export type Place = { path: string; line: number; character: number };

/** The part of a range on the line it starts on. */
const startPart = ({ start, end_ }: A.CodeRange): Name => ({
  start: start.character,
  end: end_.line === start.line ? end_.character : Infinity,
});

/** Whether a name that was found is the one at a place. */
export const isAt = (l: A.Location, at: Place) =>
  l.path === at.path && l.range.start.line + 1 === at.line && holds(startPart(l.range), at.character);

function byLine(locations: readonly A.Location[]): Entry[] {
  const lines = new Map<number, Entry>();
  for (const { range } of locations) {
    const line = range.start.line + 1;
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
  const segments: Segment[] = [];
  let at = 0;
  for (const n of [...names].sort((a, b) => a.start - b.start)) {
    const [start, end] = [Math.max(at, moved(n.start)), moved(n.end)];
    if (end <= start) continue;
    segments.push({ text: shown.slice(at, start), changed: false }, { text: shown.slice(start, end), changed: true });
    at = end;
  }
  segments.push({ text: shown.slice(at), changed: false });
  return {
    segments: segments.filter((s) => s.text !== ""),
    text: shown,
    runs: runs.filter(([, end]) => end > by).map(([start, end, c]): Run => [moved(start), moved(end), c]),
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
