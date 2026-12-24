import { createSignal } from "solid-js";
import type { ParsedFile } from "../code/diffs";
import { highlights } from "../highlight/highlight";
import type { FileColours } from "./line-view";

/** The highlights of a diff's files, each asked for once. A file is named by
    its place in the diff, but what it has is kept by the file itself, as
    another diff may have another file there. */
export function createFileColours(files: () => ParsedFile[]) {
  const [colours, setColours] = createSignal<ReadonlyMap<ParsedFile, FileColours>>(new Map());
  const asked = new WeakSet<ParsedFile>();
  return {
    of: (index: number): FileColours | undefined => colours().get(files()[index]!),
    load: (index: number) => {
      const p = files()[index]!;
      if (asked.has(p)) return;
      asked.add(p);
      const { old, new_ } = p.file;
      void Promise.all([old && highlights(old), new_ && highlights(new_)]).then(([old, new_]) => {
        if (old || new_) setColours((m) => new Map(m).set(p, { old, new_ }));
      });
    },
  };
}
