import { For, Show } from "solid-js";
import type * as A from "../api";
import { MarkdownEditor } from "./editor";
import { useAction } from "../lib/action";
import { transition } from "../lib/format";
import { kept, keptSignals } from "../lib/kept-signals";
import { ActionError } from "../ui/ui";
import { type Write, mainWrite, reviewing, type Drafting, entryThread, written } from "./draft";
import { PendingEntry } from "./pending";

/** The text of each thread's reply box, by review and thread. */
const replyTexts = keptSignals("");

/** What each thread's footer is sending, and why it failed, by review and
    thread, as a change to the thread can draw the footer anew meanwhile. */
const replyActions = kept(useAction);

/** Under a thread: your drafted replies and changes to it, and a box to write
    more. What you write is published at once unless you have started a review,
    which it then joins. */
export function ThreadFooter(props: { thread: A.Thread; drafting?: Drafting }) {
  return <Show when={props.drafting}>{(d) => <Footer thread={props.thread} drafting={d()} />}</Show>;
}

function Footer(props: { thread: A.Thread; drafting: Drafting }) {
  const mine = () => props.drafting.entries.filter((e) => entryThread(e) === props.thread.n);
  const changing = () => mine().some((e) => e.action.kind === "Set_state");
  const key = `${props.drafting.review} ${props.thread.n}`;
  const [text, setText] = replyTexts(key);
  const action = replyActions(key);
  const body = () => written(text());
  const send = (write: Write, request: A.DraftRequest) =>
    void action.run(() => write(request, () => setText("")));
  const replyWith = (write: Write) => {
    const b = body();
    if (b !== undefined) send(write, { kind: "Reply", value: { thread: props.thread.n, body: b } });
  };
  const write = () => mainWrite(props.drafting);
  const reply = () => replyWith(write());
  const draft = () => replyWith(props.drafting.add);
  return (
    <>
      <For each={mine()}>{(e) => <PendingEntry entry={e} changes={props.drafting} />}</For>
      <div class="thread-footer">
        <MarkdownEditor
          class="reply-text"
          classList={{ "reply-text-open": text() !== "" }}
          placeholder="Reply…"
          value={text()}
          onInput={setText}
          submit={reply}
          submitShifted={draft}
        />
        <ActionError error={action.error()} />
        <div class="reply-actions">
          <span class="muted reply-hint">⌘/Ctrl+Enter to {reviewing(props.drafting) ? "add to your review" : "reply, with Shift to start a review"}.</span>
          <Show when={!changing()}>
            <For each={props.thread.valid_transitions}>
              {(state) => (
                <button
                  class="button"
                  disabled={action.busy()}
                  title={`${reviewing(props.drafting) ? "Add this change to your review" : "Publish this change"}${body() ? " with your reply" : ""}`}
                  onClick={() =>
                    send(write(), { kind: "Set_state", value: { thread: props.thread.n, state, body: body() } })
                  }
                >
                  {transition(state)}
                </button>
              )}
            </For>
          </Show>
          <Show when={!reviewing(props.drafting)}>
            <button
              class="button"
              disabled={action.busy() || body() === undefined}
              onClick={draft}
            >
              Start a review
            </button>
          </Show>
          <button class="button button-primary" disabled={action.busy() || body() === undefined} onClick={reply}>
            {reviewing(props.drafting) ? "Add review comment" : "Reply"}
          </button>
        </div>
      </div>
    </>
  );
}
