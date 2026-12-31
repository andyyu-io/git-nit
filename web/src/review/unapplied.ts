import type * as A from "../api";
import { threadState } from "../lib/format.ts";

const made = (state: A.ThreadState) => `made ${threadState(state).toLowerCase()}`;

/** A change that couldn't be applied at submit. */
export const conflictText = (c: A.ConflictingChange): string =>
  `Thread ${c.thread}: ${c.conflicted_with.name} moved it to ${threadState(c.found).toLowerCase()}, so it wasn't ${made(c.wanted)}. Its comment was posted.`;

/** A change that the pull request's forge didn't make. */
export const failureText = (c: A.FailedChange): string =>
  `Thread ${c.thread} wasn't ${made(c.wanted)}, and that is still in your draft: ${c.reason}`;

/** Everything a submit left undone, for people. */
export const unapplied = ({ conflicts, failures }: A.Submitted): string[] => [
  ...conflicts.map(conflictText),
  ...failures.map(failureText),
];
