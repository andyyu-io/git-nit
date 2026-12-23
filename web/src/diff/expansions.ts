import { createSignal } from "solid-js";
import type * as A from "../api";
import { blobText } from "../lib/blobs";
import {
  expand,
  filePath,
  gaps,
  splitLines,
  stepTo,
  type Expand,
  type Expansion,
  type GapIndex,
  type ParsedFile,
  type Step,
} from "../code/diffs";
import type { LineRef } from "../lib/links";

/** The gaps expanded in a file, by its path. */
export type SavedExpansion = { path: string; gaps: Expansion };

const noExpansion: Expansion = new Map();

/** The blob whose lines fill a file's gaps: its new side, where it has an old
    side too and so can have unchanged lines the diff leaves out. */
function contextBlob(p: ParsedFile): A.BlobId | undefined {
  const f = p.file;
  if (f.changes.kind === "Binary" || p.hunks.length === 0 || !f.old || !f.new_) return undefined;
  return f.new_.blob;
}

/** The gaps between a diff's hunks: which are expanded, and the lines that fill
    them. A file is named by its place in the diff. */
export function createExpansions(files: () => ParsedFile[]) {
  const [lines, setLines] = createSignal<ReadonlyMap<A.BlobId, readonly string[]>>(new Map());
  const [expanded, setExpanded] = createSignal<ReadonlyMap<ParsedFile, Expansion>>(new Map());
  const loading = new Map<A.BlobId, Promise<readonly string[] | undefined>>();
  /** The lines of the file's new side, fetched once; undefined when it has
      no gaps to expand or its text can't be fetched. */
  const linesOf = (p: ParsedFile): Promise<readonly string[] | undefined> => {
    const blob = contextBlob(p);
    if (!blob) return Promise.resolve(undefined);
    let l = loading.get(blob);
    if (!l) {
      l = blobText(blob).then(
        (text) => {
          const ls = splitLines(text);
          setLines((m) => new Map(m).set(blob, ls));
          return ls;
        },
        (err: unknown) => {
          console.warn("no text to expand", blob, err);
          loading.delete(blob);
          return undefined;
        },
      );
      loading.set(blob, l);
    }
    return l;
  };
  const expandGap = async (index: number, gap: GapIndex, how: Expand) => {
    const p = files()[index]!;
    const ls = await linesOf(p);
    if (!ls) return;
    const g = gaps(p.hunks, ls)[gap];
    if (!g) throw new Error(`${filePath(p.file)} has no gap ${gap}`);
    setExpanded((m) => new Map(m).set(p, expand(m.get(p) ?? noExpansion, gap, g, how)));
  };
  const hiddenStep = (index: number, { side, line }: LineRef): Step | undefined => {
    const p = files()[index]!;
    const blob = contextBlob(p);
    return blob === undefined
      ? undefined
      : stepTo(p, lines().get(blob), expanded().get(p) ?? noExpansion, side, line);
  };
  return {
    /** A file's new side, once it is fetched, and which of its gaps are expanded. */
    of: (p: ParsedFile) => {
      const blob = contextBlob(p);
      return { lines: blob === undefined ? undefined : lines().get(blob), expansion: expanded().get(p) ?? noExpansion };
    },
    /** Fetches the lines that fill a file's gaps, before they are asked for. */
    load: (index: number) => void linesOf(files()[index]!),
    expand: expandGap,
    /** Whether one step of expanding shows a line that the file's rows don't. */
    canShow: (index: number, line: LineRef) => hiddenStep(index, line) !== undefined,
    /** Takes that step, if there is one. */
    show: async (index: number, line: LineRef) => {
      await linesOf(files()[index]!);
      const step = hiddenStep(index, line);
      if (step) await expandGap(index, step.gap, step.how);
    },
    /** What is expanded, to expand again with `restore`. */
    saved: (): SavedExpansion[] =>
      files().flatMap((p) => {
        const gaps = expanded().get(p);
        return gaps ? [{ path: filePath(p.file), gaps }] : [];
      }),
    restore: (saved: readonly SavedExpansion[]) => {
      const fs = files();
      setExpanded((m) => {
        const next = new Map(m);
        for (const p of fs) next.delete(p);
        return next;
      });
      for (const { path, gaps } of saved) {
        const p = fs.find((p) => filePath(p.file) === path);
        if (p) void linesOf(p).then((ls) => ls && setExpanded((m) => new Map(m).set(p, gaps)));
      }
    },
  };
}
