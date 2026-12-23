import { createMemo, createSignal } from "solid-js";
import type * as A from "../api";
import type { FileViewing } from "./diff-row-view";
import { filePath, type ParsedFile } from "../code/diffs";

/** Which files of a diff you have viewed, and how to tick or untick one. */
export type Viewing = {
  viewed: (file: A.FileDiff) => boolean;
  set: (file: A.FileDiff, viewed: boolean) => Promise<void>;
};

/** Ticking a diff's files viewed, where it offers that. A file collapses as it
    is ticked and opens as it is unticked, and goes back if that fails. */
export function createViewedFiles(
  files: () => ParsedFile[],
  viewing: () => Viewing | undefined,
  collapse: (index: number, shut: boolean) => void,
) {
  /** Files ticked or unticked whose request hasn't finished, by path: they show as asked until it does. */
  const [ticking, setTicking] = createSignal<ReadonlyMap<string, boolean>>(new Map());
  const settle = (path: string) =>
    setTicking((t) => {
      const next = new Map(t);
      next.delete(path);
      return next;
    });
  const ticks = createMemo((): FileViewing | undefined => {
    const v = viewing();
    const file = (index: number) => files()[index]!.file;
    const path = (index: number) => filePath(file(index));
    return (
      v && {
        viewed: (index) => ticking().get(path(index)) ?? v.viewed(file(index)),
        set: (index, viewed) => {
          const p = path(index);
          setTicking((t) => new Map(t).set(p, viewed));
          collapse(index, viewed);
          v.set(file(index), viewed)
            .catch((err: unknown) => {
              console.error("couldn't mark the file", p, err);
              collapse(index, !viewed);
            })
            .finally(() => settle(p));
        },
      }
    );
  });
  /** How many files are ticked; none where the diff doesn't offer it. */
  const count = () => {
    const v = ticks();
    return v ? files().filter((_, i) => v.viewed(i)).length : 0;
  };
  return { ticks, count };
}
