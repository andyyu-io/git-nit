import { createMemo, createResource } from "solid-js";
import type * as A from "../api";
import * as client from "../lib/client";
import type { Drafting } from "../threads/draft";

/** What you have drafted on a review and not yet submitted, and how to change
    it; absent once the review is closed. [refresh] reads the review again. */
export function createDrafting(review: () => A.ReviewDetail, refresh: () => void): () => Drafting | undefined {
  /** Read again on a new snapshot, which moves the lines of drafted threads. */
  const drafted = createMemo(() => ({ id: review().id, latest: review().latest_snapshot }), undefined, {
    equals: (a, b) => a?.id === b?.id && a?.latest === b?.latest,
  });
  const [draft, { mutate: setDraft }] = createResource(drafted, ({ id }) => client.draft(id));
  const setEntries = (change: (entries: A.DraftEntry[]) => A.DraftEntry[]) =>
    setDraft((d) => d && { ...d, entries: change(d.entries) });
  const canWrite = (state: A.ReviewState) => {
    switch (state.kind) {
      case "Closed":
        return false;
      case "Open":
      case "Approved":
        return true;
    }
  };
  return createMemo(() => {
    const { id, state } = review();
    if (!canWrite(state)) return undefined;
    return {
      review: id,
      entries: draft.latest?.entries ?? [],
      add: async (request) => {
        const entry = await client.addDraftEntry(id, request);
        setEntries((entries) => [...entries, entry]);
      },
      publish: async (request) => {
        const entry = await client.addDraftEntry(id, request);
        try {
          await client.submit(id, { verdict: { kind: "Comment" } });
        } catch (e) {
          setEntries((entries) => [...entries, entry]);
          throw e;
        }
        refresh();
      },
      edit: async (entry, body) => {
        const edited = await client.editDraftEntry(id, entry, { body });
        setEntries((entries) => entries.map((e) => (e.id === entry ? edited : e)));
      },
      discard: async (entry) => {
        setDraft(await client.discardDraftEntry(id, entry));
      },
      submit: async (request) => {
        const submitted = await client.submit(id, request);
        setEntries(() => []);
        refresh();
        return submitted;
      },
      commentOnReview: async (body) => {
        await client.addReviewComment(id, { body });
        refresh();
      },
    };
  });
}
