import { createSignal } from "solid-js";
import type * as A from "../api";
import { blobText } from "../lib/blobs";
import { memo } from "../lib/memo";
import { contextBlob, filePath, splitLines, type ParsedFile } from "../code/diffs";
import { carryExpansion, expand, stepTo, type Expansion, type Step } from "../code/gaps";
import type { LineRef } from "../lib/links";

/** The gaps expanded in a file, by its path. */
export type SavedExpansion = { path: string; expansion: Expansion };

const noExpansion: Expansion = new Map();

/** The gaps between a diff's hunks: which are expanded, and the lines that fill
    them. A file is named by its place in the diff. */
export function createExpansions(files: () => ParsedFile[]) {
  const [lines, setLines] = createSignal<ReadonlyMap<A.BlobId, readonly string[]>>(new Map());
  const [expanded, setExpanded] = createSignal<ReadonlyMap<ParsedFile, Expansion>>(new Map());
  /** What is carried to a file whose lines aren't fetched yet. */
  const carried = new WeakMap<ParsedFile, Expansion>();
  const readLines = memo(
    (blob: A.BlobId) => blob,
    async (blob) => {
      const read = splitLines(await blobText(blob));
      setLines((m) => new Map(m).set(blob, read));
      return read;
    },
  );
  /** The lines of the file's new side, fetched once; undefined when it has
      no gaps to expand or its text can't be fetched. */
  const linesOf = async (p: ParsedFile): Promise<readonly string[] | undefined> => {
    const blob = contextBlob(p);
    if (!blob) return undefined;
    try {
      return await readLines(blob);
    } catch (e) {
      console.warn("no text to expand", blob, e);
      return undefined;
    }
  };
  const expandGap = async (index: number, step: Step) => {
    const p = files()[index]!;
    if (!(await linesOf(p))) return;
    setExpanded((m) => new Map(m).set(p, expand(m.get(p) ?? noExpansion, step)));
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
      if (step) await expandGap(index, step);
    },
    /** Expands a file of a new diff as the file it was in the last one, if
        both are from the same old side, which is what has the same lines. */
    carry: (was: ParsedFile, now: ParsedFile) => {
      const e = expanded().get(was) ?? carried.get(was);
      if (!e || was.file.old?.blob !== now.file.old?.blob) return;
      const to = carryExpansion(e, was.hunks, now.hunks);
      carried.set(now, to);
      void linesOf(now).then((ls) => ls && setExpanded((m) => new Map(m).set(now, to)));
    },
    /** What is expanded, to expand again with `restore`. */
    saved: (): SavedExpansion[] =>
      files().flatMap((p) => {
        const expansion = expanded().get(p);
        return expansion ? [{ path: filePath(p.file), expansion }] : [];
      }),
    restore: (saved: readonly SavedExpansion[]) => {
      const fs = files();
      setExpanded((m) => {
        const next = new Map(m);
        for (const p of fs) next.delete(p);
        return next;
      });
      for (const { path, expansion } of saved) {
        const p = fs.find((p) => filePath(p.file) === path);
        if (p) void linesOf(p).then((ls) => ls && setExpanded((m) => new Map(m).set(p, expansion)));
      }
    },
  };
}
