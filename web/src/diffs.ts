import parseDiff from "parse-diff";
import { diffWordsWithSpace } from "diff";
import type * as A from "./api";

/** A run of a changed line, and whether it is what changed within the line. */
export type Segment = { text: string; changed: boolean };

/** A line of a hunk, without its +/- prefix. A deleted or added line that
    replaces another carries segments marking the words that differ. */
export type Line =
  | { type: "normal"; old: number; new_: number; text: string }
  | { type: "del"; old: number; text: string; segments?: Segment[] }
  | { type: "add"; new_: number; text: string; segments?: Segment[] };

export type Hunk = { header: string; lines: Line[] };

/** A file of the diff with its patch read into hunks, and how many lines it
    adds and deletes. */
export type ParsedFile = {
  file: A.FileDiff;
  hunks: Hunk[];
  additions: number;
  deletions: number;
};

/** Git's "\\ No newline at end of file" marker isn't a line of the file. */
const isLine = (c: parseDiff.Change) => !c.content.startsWith("\\");

function line(c: parseDiff.Change): Line {
  const text = c.content.slice(1);
  switch (c.type) {
    case "normal":
      return { type: "normal", old: c.ln1, new_: c.ln2, text };
    case "del":
      return { type: "del", old: c.ln, text };
    case "add":
      return { type: "add", new_: c.ln, text };
  }
}

/** Lines this long aren't diffed word by word. */
const longLine = 1000;

/** Below this share of text in common, a pair of lines reads as a rewrite,
    and highlighting words would only add noise. */
const minCommon = 0.4;

function markWords(del: Extract<Line, { type: "del" }>, add: Extract<Line, { type: "add" }>) {
  if (del.text.length > longLine || add.text.length > longLine) return;
  const parts = diffWordsWithSpace(del.text, add.text);
  const common = parts.filter((p) => !p.added && !p.removed).reduce((n, p) => n + p.value.length, 0);
  if (common / Math.max(del.text.length, add.text.length, 1) < minCommon) return;
  del.segments = parts.filter((p) => !p.added).map((p) => ({ text: p.value, changed: p.removed }));
  add.segments = parts.filter((p) => !p.removed).map((p) => ({ text: p.value, changed: p.added }));
}

/** Pairs each run of deleted lines with the run of added lines after it, line
    by line, and marks the words that differ in each pair. */
function pairRuns(lines: Line[]) {
  let i = 0;
  while (i < lines.length) {
    const dels: Extract<Line, { type: "del" }>[] = [];
    while (i < lines.length && lines[i]!.type === "del") dels.push(lines[i++] as Extract<Line, { type: "del" }>);
    const adds: Extract<Line, { type: "add" }>[] = [];
    while (i < lines.length && lines[i]!.type === "add") adds.push(lines[i++] as Extract<Line, { type: "add" }>);
    for (let k = 0; k < Math.min(dels.length, adds.length); k++) markWords(dels[k]!, adds[k]!);
    if (dels.length === 0 && adds.length === 0) i++;
  }
}

function parseFile(file: A.FileDiff): ParsedFile {
  switch (file.changes.kind) {
    case "Binary":
      return { file, hunks: [], additions: 0, deletions: 0 };
    case "Text": {
      const hunks = parseDiff(file.changes.value).flatMap((f) =>
        f.chunks.map((c): Hunk => {
          const lines = c.changes.filter(isLine).map(line);
          pairRuns(lines);
          return { header: c.content, lines };
        }),
      );
      let additions = 0;
      let deletions = 0;
      for (const h of hunks)
        for (const l of h.lines) {
          if (l.type === "add") additions++;
          if (l.type === "del") deletions++;
        }
      return { file, hunks, additions, deletions };
    }
  }
}

export const parse = (d: A.Diff): ParsedFile[] => d.files.map(parseFile);

export function filePath(f: A.FileDiff): string {
  const v = f.new_ ?? f.old;
  if (!v) throw new Error("a file diff with neither side");
  return v.path;
}

export function statusLabel(s: A.FileStatus): string {
  switch (s.kind) {
    case "Added":
      return "Added";
    case "Deleted":
      return "Deleted";
    case "Modified":
      return "Modified";
    case "Renamed":
      return "Renamed";
    case "Copied":
      return "Copied";
    case "Type_changed":
      return "Type changed";
  }
}
