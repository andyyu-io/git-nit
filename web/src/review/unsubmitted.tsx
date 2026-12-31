import { For, Show } from "solid-js";
import type * as A from "../api";
import { ThreadPath } from "../threads/comments";
import type { EntryChanges } from "../threads/draft";
import { PendingEntry, UndrawnThreadView } from "../threads/pending";
import type { Unsubmitted } from "./drafting";
import { useReview } from "./review-data";

/** What was left in your draft when the review closed, to read and discard. */
export function UnsubmittedDraft(props: { draft: Unsubmitted }) {
  return (
    <section class="unsubmitted">
      <div>The review was closed before you submitted this. Only you can see it.</div>
      <For each={props.draft.entries}>{(e) => <UnsubmittedEntry entry={e} changes={props.draft.changes} />}</For>
    </section>
  );
}

function UnsubmittedEntry(props: { entry: A.DraftEntry; changes: EntryChanges }) {
  const { action } = props.entry;
  switch (action.kind) {
    case "Start_thread":
      return <UndrawnThreadView pending={{ entry: props.entry, start: action.value }} changes={props.changes} />;
    case "Reply":
    case "Set_state":
      return <OnThread thread={action.value.thread} entry={props.entry} changes={props.changes} />;
  }
}

/** A reply or state change, under the thread it was for. */
function OnThread(props: { thread: A.ThreadNo; entry: A.DraftEntry; changes: EntryChanges }) {
  const { review } = useReview();
  const thread = () => review().threads.find((t) => t.n === props.thread);
  return (
    <div class="inline-thread inline-thread-pending">
      <div class="inline-thread-head">
        <span class="muted">On thread {props.thread}</span>
        <Show when={thread()}>{(t) => <ThreadPath of={t()} />}</Show>
      </div>
      <PendingEntry entry={props.entry} changes={props.changes} />
    </div>
  );
}
