import type * as A from "./api";

declare module "solid-js" {
  namespace JSX {
    interface ExplicitBoolAttributes {
      /** On a link, tells the router not to scroll: the page scrolls to what the link names itself. */
      noscroll: boolean;
    }
  }
}

/** Two commits to diff: what changed from one to the other. */
export type Range = { from: A.Oid; to: A.Oid };

export const rangeParam = (r: Range) => `${r.from}..${r.to}`;

/** The range in a URL, as `<from>..<to>`; undefined if it isn't one. */
export function parseRange(s: string): Range | undefined {
  const [from, to, ...rest] = s.split("..");
  return from && to && rest.length === 0 ? { from, to } : undefined;
}

export const review = (id: A.ReviewId) => `/reviews/${id}`;

export const branches = "/branches";

export const branch = (name: string) => `${branches}/${name.split("/").map(encodeURIComponent).join("/")}`;

/** A commit's own page, in the repository rather than a review. */
export const commit = (oid: A.Oid) => `/commits/${oid}`;

/** The review's Files tab, showing a range when given one, else its latest revision. */
export const files = (id: A.ReviewId, range?: Range) =>
  range ? `${review(id)}/files/${rangeParam(range)}` : `${review(id)}/files`;

export const revisionRange = (v: A.Revision): Range => ({ from: v.base, to: v.head });

/** A commit's own changes, from its first parent; undefined for a root commit. */
export function commitRange(c: A.Commit): Range | undefined {
  const parent = c.parents[0];
  return parent === undefined ? undefined : { from: parent, to: c.oid };
}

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

const encodePath = (path: string) => encodeURIComponent(path).replace(/%2F/g, "/");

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
