import { createEffect, createMemo, createSignal } from "solid-js";
import { filePath, type ParsedFile } from "../code/diffs.ts";
import { toggled } from "../lib/sets.ts";

/** Which of a diff's files are collapsed. A file is named by its place in the
    diff, but kept by the file itself, as another diff may have another file there. */
export function createCollapsedFiles(files: () => ParsedFile[]) {
  const [collapsed, setCollapsed] = createSignal<ReadonlySet<ParsedFile>>(new Set());
  /** The files that were restored, collapsed or not. */
  const restored = new WeakSet<ParsedFile>();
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
      for (const p of fs) restored.add(p);
      setCollapsed(new Set(fs.filter((p) => paths.includes(filePath(p.file)))));
    },
    /** Folds a file of a new diff as the file it was in the last one. */
    carry: (was: ParsedFile, now: ParsedFile) => {
      restored.add(now);
      if (collapsed().has(was)) setCollapsed((c) => new Set(c).add(now));
    },
    /** Collapses the files that start so, besides those collapsed already, as
        each is first shown and not after a `restore`, so what restores must be
        set up before this. Each call is a reason of its own to start collapsed,
        which can be known later than another. */
    start: (startsShut: () => ((index: number) => boolean) | undefined) => {
      const started = new WeakSet<ParsedFile>();
      createEffect(() => {
        const shut = startsShut();
        const fs = files();
        if (!shut) return;
        const starting = fs.filter((p, i) => !started.has(p) && !restored.has(p) && shut(i));
        for (const p of fs) started.add(p);
        if (starting.length > 0) setCollapsed((c) => new Set([...c, ...starting]));
      });
    },
  };
}
