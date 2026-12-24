import type { Segment } from "./diffs.ts";
import type { Run } from "../highlight/highlight.ts";
import type { Name } from "./names.ts";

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
