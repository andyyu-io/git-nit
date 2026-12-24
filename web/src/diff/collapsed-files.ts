import { createEffect, createMemo, createSignal } from "solid-js";
import { filePath, type ParsedFile } from "../code/diffs";
import { toggled } from "../lib/sets";

/** Which of a diff's files are collapsed. A file is named by its place in the
    diff, but kept by the file itself, as another diff may have another file there. */
export function createCollapsedFiles(files: () => ParsedFile[]) {
  const [collapsed, setCollapsed] = createSignal<ReadonlySet<ParsedFile>>(new Set());
  /** The diffs whose files have been collapsed as they start. */
  const started = new WeakSet<ParsedFile[]>();
  const all = () => files().every((p) => collapsed().has(p));
  return {
    /** The collapsed files' places in the diff. */
    indexes: createMemo((): ReadonlySet<number> => new Set(files().flatMap((p, i) => (collapsed().has(p) ? [i] : [])))),
    toggle: (index: number) => setCollapsed((c) => toggled(c, files()[index]!)),
    set: (index: number, shut: boolean) => {
      const p = files()[index]!;
      setCollapsed((c) => (c.has(p) === shut ? c : toggled(c, p)));
    },
    /** Whether every file is collapsed. */
    all,
    toggleAll: () => setCollapsed(new Set(all() ? [] : files())),
    /** The collapsed files' paths, to collapse again with `restore`. */
    saved: () =>
      files()
        .filter((p) => collapsed().has(p))
        .map((p) => filePath(p.file)),
    restore: (paths: readonly string[]) => {
      const fs = files();
      started.add(fs);
      setCollapsed(new Set(fs.filter((p) => paths.includes(filePath(p.file)))));
    },
    /** Collapses the files that start so, once for each diff shown and not
        after a `restore`, so what restores must be set up before this. */
    start: (startsShut: () => ((index: number) => boolean) | undefined) =>
      createEffect(() => {
        const shut = startsShut();
        const fs = files();
        if (!shut || started.has(fs)) return;
        started.add(fs);
        setCollapsed(new Set(fs.filter((_, i) => shut(i))));
      }),
  };
}
