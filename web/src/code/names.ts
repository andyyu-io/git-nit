import type * as A from "../api";

/* The names that the index has on the lines of a file. */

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

export const holds = (n: Name, character: number) => n.start <= character && character < n.end;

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
