import { For, Show } from "solid-js";
import type * as A from "../api";
import { MarkdownEditor } from "./editor";
import { useAction } from "../lib/action";
import { transition } from "../lib/format";
import { keptSignals } from "../lib/kept-signals";
import { ActionError } from "../ui/ui";
import { type Write, reviewing, type Drafting, entryThread, written } from "./draft";
import { PendingEntry } from "./pending";

/** The text of each thread's reply box, by review and thread. */
const replyTexts = keptSignals("");

/** Under a thread: your drafted replies and changes to it, and a box to write
    more. What you write is published at once unless you have started a review,
    which it then joins. */
export function ThreadFooter(props: { thread: A.Thread; drafting?: Drafting }) {
  return (
    <Show when={props.drafting}>
      {(d) => {
        const mine = () => d().entries.filter((e) => entryThread(e) === props.thread.n);
        const changing = () => mine().some((e) => e.action.kind === "Set_state");
        const [text, setText] = replyTexts(`${d().review} ${props.thread.n}`);
        const action = useAction();
        const body = () => written(text());
        const send = (write: Write, request: A.DraftRequest) =>
          void action.run(async () => {
            await write(request);
            setText("");
          });
        const replyWith = (write: Write) => {
          const b = body();
          if (b !== undefined) send(write, { kind: "Reply", value: { thread: props.thread.n, body: b } });
        };
        const write = () => (reviewing(d()) ? d().add : d().publish);
        const reply = () => replyWith(write());
        return (
          <>
            <For each={mine()}>{(e) => <PendingEntry entry={e} drafting={d()} />}</For>
            <div class="thread-footer">
              <MarkdownEditor
                class="reply-text"
                classList={{ "reply-text-open": text() !== "" }}
                placeholder="Reply…"
                value={text()}
                onInput={setText}
                submit={reply}
              />
              <ActionError error={action.error()} />
              <div class="reply-actions">
                <span class="muted reply-hint">⌘/Ctrl+Enter to {reviewing(d()) ? "add to your review" : "reply"}.</span>
                <Show when={!changing()}>
                  <For each={props.thread.valid_transitions}>
                    {(state) => (
                      <button
                        class="button"
                        disabled={action.busy()}
                        title={`${reviewing(d()) ? "Add this change to your review" : "Publish this change"}${body() ? " with your reply" : ""}`}
                        onClick={() =>
                          send(write(), { kind: "Set_state", value: { thread: props.thread.n, state, body: body() } })
                        }
                      >
                        {transition(state)}
                      </button>
                    )}
                  </For>
                </Show>
                <Show when={!reviewing(d())}>
                  <button
                    class="button"
                    disabled={action.busy() || body() === undefined}
                    onClick={() => replyWith(d().add)}
                  >
                    Start a review
                  </button>
                </Show>
                <button class="button button-primary" disabled={action.busy() || body() === undefined} onClick={reply}>
                  {reviewing(d()) ? "Add review comment" : "Reply"}
                </button>
              </div>
            </div>
          </>
        );
      }}
    </Show>
  );
}
