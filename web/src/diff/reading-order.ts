/** How a diff's files are ordered: by path, or each after those it uses. */
export type FileOrder = "path" | "dependencies";

/** Where each of [paths] is among them, in the order [ordered] has them.
    [ordered] may have more, as files from a moved base can be hidden. */
export function placesIn(paths: readonly string[], ordered: readonly string[]): number[] {
  const places = new Map(paths.map((path, place) => [path, place]));
  const found = ordered.flatMap((path) => places.get(path) ?? []);
  if (found.length !== paths.length) throw new Error("the order of a diff's files leaves some out");
  return found;
}
