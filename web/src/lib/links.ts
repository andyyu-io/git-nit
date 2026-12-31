import type * as A from "../api";

declare module "solid-js" {
  namespace JSX {
    interface ExplicitBoolAttributes {
      /** On a link, tells the router not to scroll: the page scrolls to what the link names itself. */
      noscroll: boolean;
    }
  }
}

/** A path or a branch as part of a URL, its slashes kept. */
export const encodePath = (path: string) => path.split("/").map(encodeURIComponent).join("/");

/** Two commits to diff: what changed from one to the other. */
export type Range = { from: A.Oid; to: A.Oid };

export const rangeParam = (r: Range) => `${r.from}..${r.to}`;

/** The range in a URL, as `<from>..<to>`; undefined if it isn't one. */
export function parseRange(s: string): Range | undefined {
  const [from, to, ...rest] = s.split("..");
  return from && to && rest.length === 0 ? { from, to } : undefined;
}

/** The commits a diff is between. */
export const diffRange = (d: A.Diff): Range => ({ from: d.from_, to: d.to_ });

export const review = (id: A.ReviewId) => `/reviews/${id}`;

export const branches = "/branches";

export const branch = (name: string) => `${branches}/${encodePath(name)}`;

/** A branch's page with the form to request a review of it open. */
export const requestReview = (name: string) => `${branch(name)}?request=open`;

/** Whether `?request=` says the form is open. */
export const requestOpen = (param: string | string[] | undefined) => param === "open";

/** A commit's own page, in the repository rather than a review. */
export const commit = (oid: A.Oid) => `/commits/${oid}`;

/** What the index command prints as it indexes a commit. */
export const indexLog = (oid: A.Oid) => `${commit(oid)}/index/log`;

/** A file as it is at a commit, and a line of it. */
export const file = (oid: A.Oid, path: string, line?: number) =>
  `${commit(oid)}/files/${encodePath(path)}${line === undefined ? "" : fileLine(line)}`;

/** Where a link in a text goes: out to the web, or to a file's page. */
export type LinkTo = { kind: "url" | "file"; href: string };

/** The fragment that names a line of a file's page. */
export const fileLine = (line: number) => `#L${line}`;

/** The line a file's page's fragment names, if it names one. */
export function parseFileLine(hash: string): number | undefined {
  const m = /^#L([1-9]\d*)$/.exec(hash);
  return m ? Number(m[1]) : undefined;
}

/** The review's Files tab, showing a range when given one, else its latest snapshot. */
export const files = (id: A.ReviewId, range?: Range) =>
  range ? `${review(id)}/files/${rangeParam(range)}` : `${review(id)}/files`;

/** The review's Commits tab. */
export const commits = (id: A.ReviewId) => `${review(id)}/commits`;

/** A commit's own changes, from its first parent; undefined for a root commit. */
export function commitRange(c: A.Commit): Range | undefined {
  const parent = c.parents[0];
  return parent === undefined ? undefined : { from: parent, to: c.oid };
}

/** The fragment that names a line on the page it is drawn on, a diff's or a file's. */
export type LineName = string;

/** A line of a diff by its side and number, as in `L12` (old) or `R12` (new). */
export type LineRef = { side: A.Side; line: number };

/** What a diff's URL fragment names: a file, or a line of one. Files are named
    by path, the new one when the file has two, so `#src/io.ts` is a file and
    `#src/io.ts:R12` its new line 12. */
export type Anchor = { path: string; line?: LineRef };

const sideLetter = (s: A.Side) => {
  switch (s.kind) {
    case "Old":
      return "L";
    case "New":
      return "R";
  }
};

export function anchor(a: Anchor): string {
  const line = a.line ? `:${sideLetter(a.line.side)}${a.line.line}` : "";
  return `#${encodePath(a.path)}${line}`;
}

/** The anchor a fragment names among the paths a diff has: the whole fragment
    when it is a path, else a path and a line. */
export function parseAnchor(hash: string, paths: ReadonlySet<string>): Anchor | undefined {
  const s = decodeURIComponent(hash.replace(/^#/, ""));
  if (paths.has(s)) return { path: s };
  const m = /^(.*):([LR])(\d+)$/.exec(s);
  if (!m || !paths.has(m[1]!)) return undefined;
  const side: A.Side = m[2] === "L" ? { kind: "Old" } : { kind: "New" };
  return { path: m[1]!, line: { side, line: Number(m[3]) } };
}

/** The current page's URL with one query parameter set, or removed when undefined. */
export function withParam(location: { pathname: string; search: string }, name: string, value: string | undefined): string {
  const q = new URLSearchParams(location.search);
  if (value === undefined) q.delete(name);
  else q.set(name, value);
  const s = q.toString();
  return s ? `${location.pathname}?${s}` : location.pathname;
}
