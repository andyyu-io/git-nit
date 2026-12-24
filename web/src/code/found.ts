import type * as A from "../api";
import { type Name, holds } from "./names.ts";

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
