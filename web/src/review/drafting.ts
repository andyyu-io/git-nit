import { createMemo, createResource } from "solid-js";
import type * as A from "../api";
import * as client from "../lib/client";
import { NoAnswer } from "../lib/failure";
import { keepItems } from "../lib/keep-items";
import type { Drafting } from "../threads/draft";

const keepDraft = (before: A.Draft | undefined, after: A.Draft): A.Draft => ({
  ...after,
  entries: keepItems(before?.entries ?? [], after.entries, (e) => e.id),
});

/** What you have drafted on a review and not yet submitted, and how to change
    it; absent where you may not publish, such as once the review is closed. [refresh] reads the review again. */
export function createDrafting(review: () => A.ReviewDetail, refresh: () => void): () => Drafting | undefined {
  /** Read again on a new patchset, which moves the lines of drafted threads. */
  const drafted = createMemo(() => ({ id: review().id, latest: review().latest_patchset }), undefined, {
    equals: (a, b) => a?.id === b?.id && a?.latest === b?.latest,
  });
  const [draft, { mutate: setDraft }] = createResource(drafted, async ({ id }, { value }: { value?: A.Draft }) =>
    keepDraft(value, await client.draft(id)),
  );
  const reread = async () => {
    const read = await client.draft(review().id);
    setDraft((d) => keepDraft(d, read));
  };
  /** Reads the draft and the review again after a submit failed, unless there
      is no server to ask: on a pull request, some of it may have been published. */
  const readAgain = (failure: unknown) => {
    if (failure instanceof NoAnswer) return;
    reread().catch((e) => console.warn("reading the draft again failed", e));
    refresh();
  };
  const setEntries = (change: (entries: A.DraftEntry[]) => A.DraftEntry[]) =>
    setDraft((d) => d && { ...d, entries: change(d.entries) });
  const canWrite = ({ state, verdicts }: A.ReviewDetail) => {
    if (verdicts.length === 0) return false;
    switch (state.kind) {
      case "Closed":
        return false;
      case "Open":
      case "Approved":
        return true;
    }
  };
  return createMemo(() => {
    const { id } = review();
    if (!canWrite(review())) return undefined;
    return {
      review: id,
      entries: draft.latest?.entries ?? [],
      add: async (request, stored) => {
        const entry = await client.addDraftEntry(id, request);
        stored();
        setEntries((entries) => [...entries, entry]);
      },
      publish: async (request, stored) => {
        const entry = await client.addDraftEntry(id, request);
        stored();
        try {
          await client.submit(id, { verdict: { kind: "Comment" } });
        } catch (e) {
          setEntries((entries) => [...entries, entry]);
          readAgain(e);
          throw e;
        }
        refresh();
      },
      edit: async (entry, body) => {
        const edited = await client.editDraftEntry(id, entry, { body });
        setEntries((entries) => entries.map((e) => (e.id === entry ? edited : e)));
      },
      discard: async (entry) => {
        const left = await client.discardDraftEntry(id, entry);
        setDraft((d) => keepDraft(d, left));
      },
      submit: async (request) => {
        let submitted: A.Submitted;
        try {
          submitted = await client.submit(id, request);
        } catch (e) {
          readAgain(e);
          throw e;
        }
        setEntries(() => []);
        refresh();
        return submitted;
      },
    };
  });
}
