import type * as A from "../api";
import { Sources } from "../code/sources";
import type { QuotedFrom } from "../threads/quoted";
import { quotedCommit } from "./snapshots";

/** Where a review's threads quote from. Each commit's files are read once, for every quote. */
export function createQuotedFrom(review: () => A.ReviewDetail): QuotedFrom {
  const byCommit = new Map<A.Oid, Sources>();
  return (n, side) => {
    const commit = quotedCommit(review(), n, side);
    if (commit === undefined) return undefined;
    const sources = byCommit.get(commit) ?? new Sources(commit);
    byCommit.set(commit, sources);
    return sources;
  };
}
