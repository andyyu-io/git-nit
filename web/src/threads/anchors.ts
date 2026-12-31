import type * as A from "../api";

/** Where a thread's lines, or those in their place, are in the latest snapshot, unless it is outdated. */
export function currentLines(t: { anchor: A.Anchor }): A.CurrentLines | undefined {
  switch (t.anchor.kind) {
    case "Current":
    case "Modified":
      return t.anchor.value;
    case "Outdated":
      return undefined;
  }
}

/** Whether the latest snapshot's diff draws a thread: one whose lines were modified, only until it's resolved. */
export function isInDiff(t: { anchor: A.Anchor; state: A.ThreadState }): boolean {
  switch (t.anchor.kind) {
    case "Current":
      return true;
    case "Modified":
      return t.state.kind !== "Resolved";
    case "Outdated":
      return false;
  }
}
