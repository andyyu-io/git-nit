/** A file of the repository, and the line or the heading of it that a
    fragment names. The heading is as written, so escapes stay. */
export type FilePlace = { path: string; line: number | undefined; heading: string | undefined };

const scheme = /^(?:[a-z][a-z\d+.-]*:|\/\/)/i;

/** Whether a destination is a URL, not a path. */
export const isUrl = (destination: string) => scheme.test(destination);

export function decoded(s: string): string | undefined {
  try {
    return decodeURIComponent(s);
  } catch {
    return undefined;
  }
}

/** A path without its `.` and `..`; undefined if it leaves the repository. */
function resolved(path: string): string | undefined {
  const names: string[] = [];
  for (const name of path.split("/")) {
    if (name === "" || name === ".") continue;
    if (name !== "..") names.push(name);
    else if (names.pop() === undefined) return undefined;
  }
  return names.length === 0 ? undefined : names.join("/");
}

/** The file that a link's destination in a markdown file names, as GitHub reads
    it: from the file's directory, or from the repository's root after a `/`.
    Nothing for a URL, a heading of the same file or a directory written with
    its `/`. */
export function fileNamed(destination: string, from: string): FilePlace | undefined {
  const target = destination.replace(/^<(.*)>$/, "$1");
  if (isUrl(target)) return undefined;
  const [, written, fragment] = /^([^?#]*)(?:\?[^#]*)?(?:#(.*))?$/.exec(target) ?? [];
  const path = written && decoded(written);
  if (!path || /(?:^|\/)\.{0,2}$/.test(path)) return undefined;
  const directory = path.startsWith("/") ? "" : from.slice(0, from.lastIndexOf("/") + 1);
  const file = resolved(directory + path);
  if (file === undefined) return undefined;
  const line = /^L([1-9]\d*)$/.exec(fragment ?? "")?.[1];
  const heading = fragment && !/^L\d/.test(fragment) ? fragment : undefined;
  return { path: file, line: line === undefined ? undefined : Number(line), heading };
}
