import { createContext, useContext } from "solid-js";
import type * as A from "../api";
import type { Span } from "./diff-rows";
import type { Line } from "../code/diffs";
import type { KeptFocus } from "../lib/kept-focus";
import type { LineName } from "../lib/links";
import type { Spot } from "../code/names";
import type { Peek } from "../code/peek";
import type { Drafting, Write } from "../threads/draft";

/** How lines of the diff start threads, where they can. */
export type Commenting = {
  /** Starts picking lines at one, from its comment button. */
  begin: (file: number, side: A.Side, line: number) => void;
  /** The pointer is over a line, or over one half of a split line. */
  over: (file: number, line: Line, side?: A.Side) => void;
  /** The lines picked, or those the comment box is for. */
  picked: () => Span | undefined;
  text: () => string;
  setText: (text: string) => void;
  cancel: () => void;
  submit: (span: Span, write: Write) => Promise<void>;
  drafting: Drafting;
  focus: KeptFocus;
};

/** Ticking files viewed, by their place in the diff. */
export type FileViewing = { viewed: (file: number) => boolean; set: (file: number, viewed: boolean) => void };

/** What a diff shares with everything drawn in it. What changes while it is
    shown is read through a function, as a provider's value is read once. */
type DiffContext = {
  /** Absent where the diff can't start threads. */
  commenting: () => Commenting | undefined;
  /** Absent where the diff doesn't offer ticking files viewed. */
  viewing: () => FileViewing | undefined;
  /** How many of a file's threads aren't resolved, drafted ones included. */
  threadsLeft: (file: number) => number;
  /** The page of a file, as the diff leaves it or, deleted, as it was; absent for a submodule. */
  pageOf: (file: number) => string | undefined;
  /** The commit, path and line that a line on one side of a file is. */
  spotOf: (file: number, side: A.Side, line: number) => Spot;
  /** Its name on the page. */
  nameOf: (file: number, side: A.Side, line: number) => LineName;
  /** Where its names are shown. */
  peek: Peek;
};

export const DiffContext = createContext<DiffContext>();

export function useDiff(): DiffContext {
  const diff = useContext(DiffContext);
  if (!diff) throw new Error("part of a diff drawn outside one");
  return diff;
}
