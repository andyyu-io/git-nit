import { createEffect, createSignal } from "solid-js";
import { filePath, type ParsedFile } from "../code/diffs";

/** Which of a diff's files are collapsed, by their place in it. */
export function createCollapsedFiles(files: () => ParsedFile[]) {
  const [collapsed, setCollapsed] = createSignal<ReadonlySet<number>>(new Set());
  /** The diffs whose files have been collapsed as they start. */
  const started = new WeakSet<ParsedFile[]>();
  const all = () => collapsed().size === files().length;
  return {
    indexes: collapsed,
    toggle: (index: number) =>
      setCollapsed((c) => {
        const next = new Set(c);
        if (!next.delete(index)) next.add(index);
        return next;
      }),
    set: (index: number, shut: boolean) =>
      setCollapsed((c) => {
        const next = new Set(c);
        if (shut) next.add(index);
        else next.delete(index);
        return next;
      }),
    /** Whether every file is collapsed. */
    all,
    toggleAll: () => setCollapsed(all() ? new Set<number>() : new Set(files().map((_, i) => i))),
    /** The collapsed files' paths, to collapse again with `restore`. */
    saved: () => [...collapsed()].map((i) => filePath(files()[i]!.file)),
    restore: (paths: readonly string[]) => {
      const fs = files();
      started.add(fs);
      setCollapsed(new Set(fs.flatMap((p, i) => (paths.includes(filePath(p.file)) ? [i] : []))));
    },
    /** Collapses the files that start so, once for each diff shown and not
        after a `restore`, so what restores must be set up before this. */
    start: (startsShut: () => ((index: number) => boolean) | undefined) =>
      createEffect(() => {
        const shut = startsShut();
        const fs = files();
        if (!shut || started.has(fs)) return;
        started.add(fs);
        setCollapsed(new Set(fs.flatMap((_, i) => (shut(i) ? [i] : []))));
      }),
  };
}
