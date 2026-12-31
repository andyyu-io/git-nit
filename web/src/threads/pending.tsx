import { Show, type JSX } from "solid-js";
import type * as A from "../api";
import { MarkdownEditor } from "./editor";
import { useAction } from "../lib/action";
import { transition } from "../lib/format";
import { keptSignals } from "../lib/kept-signals";
import { Markdown } from "../code/markdown";
import { me } from "../lib/me";
import { ActionError, AuthorAvatar, AuthorName } from "../ui/ui";
import { AnchorPill, currentLabel, QuotedIfModified, ThreadPath } from "./comments";
import { type EntryChanges, type PendingThread, written } from "./draft";
import { Quoted } from "./quoted";

/** The new text of each draft entry being edited; undefined while it isn't being
    edited. An id can be used again once its entry is gone, so the key has when
    it was drafted too. */
const editTexts = keptSignals<string | undefined>(undefined);

/** A reply or state change in your draft, as drawn in its thread. */
export function PendingEntry(props: { entry: A.DraftEntry; changes: EntryChanges }) {
  const what = (): { change?: A.ThreadState; body?: string } => {
    const a = props.entry.action;
    switch (a.kind) {
      case "Start_thread":
        throw new Error("a new thread drawn as a reply");
      case "Reply":
        return { body: a.value.body };
      case "Set_state":
        return { change: a.value.state, body: a.value.body };
    }
  };
  return (
    <PendingComment class="comment-pending" entry={props.entry} body={what().body} changes={props.changes}>
      <span class="pill pill-pending">Pending</span>
      <Show when={what().change}>{(s) => <span class="pending-change">{transition(s())}</span>}</Show>
    </PendingComment>
  );
}

/** A comment in your draft, with buttons to edit, where that can be done, and
    discard its entry. Its children follow your name. */
function PendingComment(props: {
  class?: string;
  entry: A.DraftEntry;
  body: string | undefined;
  changes: EntryChanges;
  children?: JSX.Element;
}) {
  const [text, setText] = editTexts(`${props.entry.id} ${props.entry.drafted_at}`);
  const action = useAction();
  let area: HTMLTextAreaElement | undefined;
  const edit = () => {
    setText(props.body ?? "");
    area?.focus({ preventScroll: true });
  };
  const editing = () => props.changes.edit !== undefined && text() !== undefined;
  const save = () => {
    const change = props.changes.edit;
    const body = written(text());
    if (body === undefined || change === undefined) return;
    void action.run(async () => {
      await change(props.entry.id, body);
      setText(undefined);
    });
  };
  return (
    <div class={`comment ${props.class ?? ""}`}>
      <AuthorAvatar author={me()} size={24} />
      <div class="comment-main">
        <div>
          <b>
            <AuthorName author={me()} />
          </b>{" "}
          {props.children}
        </div>
        <Show
          when={editing()}
          fallback={
            <Show when={props.body}>
              {(b) => (
                <div class="body">
                  <Markdown source={b()} />
                </div>
              )}
            </Show>
          }
        >
          <div class="comment-edit">
            <MarkdownEditor
              ref={(el) => (area = el)}
              class="composer-text"
              placeholder="Leave a comment"
              value={text() ?? ""}
              onInput={setText}
              submit={save}
            />
            <div class="composer-actions">
              <span class="muted">⌘/Ctrl+Enter to save.</span>
              <button class="button" onClick={() => setText(undefined)}>
                Cancel
              </button>
              <button
                class="button button-primary"
                disabled={action.busy() || written(text()) === undefined}
                onClick={save}
              >
                Save
              </button>
            </div>
          </div>
        </Show>
        <ActionError error={action.error()} />
      </div>
      <Show when={!editing()}>
        <div class="comment-actions">
          <Show when={props.changes.edit}>
            <button class="button button-small" disabled={action.busy()} onClick={edit}>
              Edit
            </button>
          </Show>
          <button
            class="button button-small"
            disabled={action.busy()}
            onClick={() => void action.run(() => props.changes.discard(props.entry.id))}
          >
            Discard
          </button>
        </div>
      </Show>
    </div>
  );
}

/** A thread you have drafted, as drawn in the diff. */
export function PendingThreadView(props: { pending: PendingThread; changes: EntryChanges }) {
  const s = () => props.pending.start;
  return (
    <div class="inline-thread inline-thread-pending">
      <div class="inline-thread-head">
        <span class="muted">
          {currentLabel(s())}
        </span>
        <span class="thread-head-end">
          <AnchorPill anchor={s().anchor} />
          <span class="pill pill-pending">Pending</span>
        </span>
      </div>
      <QuotedIfModified on={s()} patchset={props.pending.entry.patchset} />
      <PendingComment entry={props.pending.entry} body={s().body} changes={props.changes} />
    </div>
  );
}

/** A thread you have drafted that the diff doesn't draw, with the lines it was drafted on. */
export function UndrawnThreadView(props: { pending: PendingThread; changes: EntryChanges }) {
  const s = () => props.pending.start;
  return (
    <div class="inline-thread inline-thread-pending">
      <div class="inline-thread-head">
        <ThreadPath of={s()} />
        <AnchorPill anchor={s().anchor} />
      </div>
      <Quoted of={s()} patchset={props.pending.entry.patchset} />
      <PendingComment entry={props.pending.entry} body={s().body} changes={props.changes} />
    </div>
  );
}
