import { createTwoFilesPatch } from "diff";
import type * as A from "../api.ts";
import { parse, type Hunk } from "./diffs.ts";

export const version = (path: string): A.FileVersion => ({ path, blob: "0", mode: { kind: "Regular" } });

/** The hunks of the diff between two texts, with git's three lines of context. */
export function hunks(before: string, after: string): Hunk[] {
  const patch = createTwoFilesPatch("a", "b", before, after, "", "", { context: 3 });
  const file: A.FileDiff = {
    status: { kind: "Modified" },
    old: version("f"),
    new_: version("f"),
    changes: { kind: "Text", value: patch.slice(patch.indexOf("@@")) },
    generated: false,
  };
  const [parsed] = parse({ from_: "0", to_: "1", files: [file] });
  return parsed!.hunks;
}
