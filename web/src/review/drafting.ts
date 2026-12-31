import { createMemo, createResource } from "solid-js";
import type * as A from "../api";
import * as client from "../lib/client";
import { NoAnswer } from "../lib/failure";
import { keepItems } from "../lib/keep-items";
import type { Drafting, EntryChanges } from "../threads/draft";
import { failureText } from "./unapplied";

const keepDraft = (before: A.Draft | undefined, after: A.Draft): A.Draft => ({
  ...after,
  entries: keepItems(before?.entries ?? [], after.entries, (e) => e.id),
});

/** Your draft on a closed review, which can no longer be submitted. It has an entry at least. */
export type Unsubmitted = { entries: readonly A.DraftEntry[]; changes: EntryChanges };

function isClosed(state: A.ReviewState): boolean {
  switch (state.kind) {
    case "Closed":
      return true;
    case "Open":
    case "Approved":
      return false;
  }
}

/** What you have drafted on a review and not yet submitted, and how to change
    it. [refresh] reads the review again. */
export function createDrafting(review: () => A.ReviewDetail, refresh: () => void) {
  const closed = () => isClosed(review().state);
  /** Read again on a new patchset, which moves the lines of drafted threads,
      and when the review closes, as it may have been submitted before that. */
  const drafted = createMemo(
    () => ({ id: review().id, latest: review().latest_patchset, closed: closed() }),
    undefined,
    { equals: (a, b) => a?.id === b?.id && a?.latest === b?.latest && a?.closed === b?.closed },
  );
  const [draft, { mutate: setDraft }] = createResource(drafted, async ({ id }, { value }: { value?: A.Draft }) =>
    keepDraft(value, await client.draft(id)),
  );
  const reread = async () => {
    try {
      const read = await client.draft(review().id);
      setDraft((d) => keepDraft(d, read));
    } catch (e) {
      console.warn("reading the draft again failed", e);
    }
  };
  /** Reads the draft and the review again after a submit failed, unless there
      is no server to ask: on a pull request, some of it may have been published. */
  const readAgain = (failure: unknown) => {
    if (failure instanceof NoAnswer) return;
    void reread();
    refresh();
  };
  const setEntries = (change: (entries: A.DraftEntry[]) => A.DraftEntry[]) =>
    setDraft((d) => d && { ...d, entries: change(d.entries) });
  /** Adds an entry, unless the draft was read with it meanwhile. */
  const addEntry = (entry: A.DraftEntry) =>
    setEntries((entries) => (entries.some((e) => e.id === entry.id) ? entries : [...entries, entry]));
  const discard = async (entry: A.DraftEntryId) => {
    const left = await client.discardDraftEntry(review().id, entry);
    setDraft((d) => keepDraft(d, left));
  };
  /** Absent where you may not publish, such as once the review is closed. */
  const drafting = createMemo((): Drafting | undefined => {
    const { id, verdicts } = review();
    if (closed() || verdicts.length === 0) return undefined;
    return {
      review: id,
      entries: draft.latest?.entries ?? [],
      add: async (request, stored) => {
        const entry = await client.addDraftEntry(id, request);
        stored();
        addEntry(entry);
      },
      publish: async (request, stored) => {
        const entry = await client.addDraftEntry(id, request);
        stored();
        let submitted: A.Submitted;
        try {
          submitted = await client.submit(id, { verdict: { kind: "Comment" } });
        } catch (e) {
          addEntry(entry);
          readAgain(e);
          throw e;
        }
        await reread();
        refresh();
        if (submitted.failures.length === 0) return;
        throw new Error(submitted.failures.map(failureText).join(" "));
      },
      edit: async (entry, body) => {
        const edited = await client.editDraftEntry(id, entry, { body });
        setEntries((entries) => entries.map((e) => (e.id === entry ? edited : e)));
      },
      discard,
      submit: async (request) => {
        let submitted: A.Submitted;
        try {
          submitted = await client.submit(id, request);
        } catch (e) {
          readAgain(e);
          throw e;
        }
        await reread();
        refresh();
        return submitted;
      },
      commentOnReview: async (body) => {
        try {
          await client.addReviewComment(id, { body });
        } finally {
          refresh();
        }
      },
    };
  });
  const unsubmitted = createMemo((): Unsubmitted | undefined => {
    const entries = draft.latest?.entries ?? [];
    return closed() && entries.length > 0 ? { entries, changes: { discard } } : undefined;
  });
  return { drafting, unsubmitted };
}
