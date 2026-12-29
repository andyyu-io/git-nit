import type { Highlights, Run } from "../highlight/highlight.ts";
import { fileNamed } from "../lib/destination.ts";
import { isMarkdown } from "../lib/filetype.ts";
import { file, type LinkTo } from "../lib/links.ts";
import { stretches } from "../lib/urls.ts";
import type { Spot } from "./names.ts";

/** A stretch of a line, and where it goes if it is a link. */
export type Linked = { text: string; to: LinkTo | undefined };

/** What the markdown grammars capture a link's destination as. */
const destination = "text.uri";

/** The page of the file that a destination in a markdown file names, at the same commit. */
export function fileLink(destination: string, from: Pick<Spot, "commit" | "path">): LinkTo | undefined {
  const named = fileNamed(destination, from.path);
  if (!named) return undefined;
  const page = file(from.commit, named.path, named.line);
  return { kind: "file", href: named.heading === undefined ? page : `${page}#${named.heading}` };
}

/** Whether a run is all of a destination: an escape in one cuts it into several. */
const isWhole = (text: string, [start, end]: Run) =>
  /^[\s(]?$/.test(text.slice(Math.max(start - 1, 0), start)) && /^[\s)]?$/.test(text.slice(end, end + 1));

const webLinks = (text: string): Linked[] =>
  stretches(text).map((s) => ({ text: s.text, to: s.isUrl ? { kind: "url", href: s.text } : undefined }));

/** Cuts a line of a file where its links begin and end: its web URLs, and in
    markdown the destinations that name a file, at the line's commit. */
export function linksIn(text: string, spot: Spot, highlights: Highlights | undefined): Linked[] {
  const out: Linked[] = [];
  let at = 0;
  const runs = highlights && isMarkdown(spot.path) ? (highlights.lines[spot.line - 1] ?? []) : [];
  for (const run of runs) {
    const [start, end, capture] = run;
    if (highlights!.names[capture] !== destination || !isWhole(text, run)) continue;
    const to = fileLink(text.slice(start, end), spot);
    if (!to) continue;
    out.push(...webLinks(text.slice(at, start)), {
      text: text.slice(start, end),
      to,
    });
    at = end;
  }
  return [...out, ...webLinks(text.slice(at))];
}
