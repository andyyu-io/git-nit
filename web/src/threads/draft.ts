import type * as A from "../api";
import { currentLines } from "./anchors.ts";
import { canDraw, type ParsedFile } from "../code/diffs.ts";

/** A thread in your draft, not yet submitted. */
export type PendingThread = { entry: A.DraftEntry; start: A.ThreadStart };

/** Writes an entry on a review. [stored] is called once the entry is in your
    draft, after which writing it again would make a second one, even if
    publishing it then fails. */
export type Write = (request: A.DraftRequest, stored: () => void) => Promise<void>;

/** Whether you have started a review: what you write next joins it. */
export const reviewing = (d: Drafting) => d.entries.length > 0;

/** How a box's green button writes: at once, unless you have started a review. */
export const mainWrite = (d: Drafting): Write => (reviewing(d) ? d.add : d.publish);

/** Your draft on a review, and how to change it. Absent where you can't
    write: a closed review. */
export type Drafting = {
  review: A.ReviewId;
  entries: readonly A.DraftEntry[];
  /** Adds an entry to the draft. */
  add: Write;
  /** Adds an entry and submits the draft at once: for when it is empty. If
      submitting fails, or the forge of a pull request doesn't make the change,
      the entry stays in the draft. */
  publish: Write;
  /** Replaces an entry's text. */
  edit: (entry: A.DraftEntryId, body: string) => Promise<void>;
  discard: (entry: A.DraftEntryId) => Promise<void>;
  /** Publishes the draft as one batch. */
  submit: (request: A.BatchRequest) => Promise<A.Submitted>;
  /** Publishes a comment on the review as a whole at once, leaving the draft as it is. */
  commentOnReview: (body: string) => Promise<void>;
};

/** What can be done to an entry of your draft; once the review is closed, it can't be edited. */
export type EntryChanges = Pick<Drafting, "discard"> & Partial<Pick<Drafting, "edit">>;

/** The new threads of a draft. */
export function pendingThreads(d: Drafting): PendingThread[] {
  return d.entries.flatMap((e) =>
    e.action.kind === "Start_thread" ? [{ entry: e, start: e.action.value }] : [],
  );
}

/** The new threads of a draft that the latest patchset's diff doesn't draw:
    outdated ones, and once its files are read, those in a file it doesn't have. */
export function undrawnThreads(d: Drafting, files: readonly ParsedFile[] | undefined): PendingThread[] {
  return pendingThreads(d).filter(({ start }) => {
    const at = currentLines(start);
    return at === undefined || (files !== undefined && !canDraw(files, at.path, start.side, at.line_end));
  });
}

/** The thread a draft entry acts on, if it acts on a published one. */
export function entryThread(e: A.DraftEntry): A.ThreadNo | undefined {
  switch (e.action.kind) {
    case "Start_thread":
      return undefined;
    case "Reply":
      return e.action.value.thread;
    case "Set_state":
      return e.action.value.thread;
  }
}

/** The text, unless it is blank. */
export const written = (text: string | undefined) => (text === undefined || text.trim() === "" ? undefined : text);
