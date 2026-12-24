import type * as A from "../api";
import { readNames } from "../code/file-names";
import { followIndex, isIndexed } from "../code/index-follower";
import type { Range } from "../lib/links";

/** The code indexes of the two commits a diff is between. The new one is
    indexed next, as the one being viewed. */
export function followIndexes(range: () => Range) {
  const from = followIndex(() => range().from, "follow");
  const to = followIndex(() => range().to, "view");
  const oldIndexed = () => isIndexed(from(), range().from);
  const newIndexed = () => isIndexed(to(), range().to);
  return {
    /** What was last heard about the new side's index. */
    to,
    /** Said once the new side is indexed, as the names on deleted lines then differ from the others. */
    note: () =>
      newIndexed() && from() && !oldIndexed()
        ? "Not on deleted lines, as the commit they are from isn't indexed."
        : undefined,
    /** Reads the names on each side of a file that is indexed. */
    readNames: ({ old, new_ }: A.FileDiff) => {
      if (old && oldIndexed()) void readNames(range().from, old.path);
      if (new_ && newIndexed()) void readNames(range().to, new_.path);
    },
  };
}
