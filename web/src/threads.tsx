import { createSignal, For, onMount, Show } from "solid-js";
import type * as A from "./api";
import { ApiError } from "./client";
import { ago, fullTime } from "./format";
import { Markdown } from "./markdown";
import { me } from "./me";
import { AuthorAvatar, AuthorName, ThreadStatePill } from "./ui";

export function Comments(props: { comments: A.Comment[] }) {
  return (
    <For each={props.comments}>
      {(c) => (
        <div class="comment">
          <AuthorAvatar author={c.author} size={24} />
          <div class="comment-main">
            <div>
              <b>
                <AuthorName author={c.author} />
              </b>{" "}
              <span class="muted" title={fullTime(c.created_at)}>
                {ago(c.created_at)}
              </span>
            </div>
            <div class="body">
              <Markdown source={c.body} />
            </div>
            <Show when={c.suggestion}>
              {(s) => (
                <div class="suggestion">
                  <div class="suggestion-head">Suggested change</div>
                  <pre>{s()}</pre>
                </div>
              )}
            </Show>
          </div>
        </div>
      )}
    </For>
  );
}

/** "Line 3" or "Lines 3–5". */
export const linesLabel = (start: number, end: number) => (start === end ? `Line ${start}` : `Lines ${start}–${end}`);

/** A thread as drawn in the diff, under the lines it is on. */
export function InlineThread(props: { thread: A.Thread }) {
  const t = () => props.thread;
  return (
    <div class="inline-thread">
      <div class="inline-thread-head">
        <span class="muted">{linesLabel(t().line_start, t().line_end)}</span>
        <ThreadStatePill state={t().state} />
      </div>
      <Comments comments={t().comments} />
    </div>
  );
}

/** A thread in your draft, not yet submitted. */
export type PendingThread = { entry: A.DraftEntryId; start: A.ThreadStart };

/** What the diff needs to start threads: your draft's new threads, and how to
    add one or discard one. Absent where threads can't be started. */
export type Drafting = {
  pending: readonly PendingThread[];
  start: (request: A.NewThreadRequest) => Promise<void>;
  discard: (entry: A.DraftEntryId) => Promise<void>;
};

const message = (e: unknown) => (e instanceof ApiError || e instanceof Error ? e.message : String(e));

/** Runs an action from a button: one at a time, keeping its error to show. */
function useAction() {
  const [busy, setBusy] = createSignal(false);
  const [error, setError] = createSignal<string>();
  const run = async (f: () => Promise<void>) => {
    if (busy()) return;
    setBusy(true);
    setError(undefined);
    try {
      await f();
    } catch (e) {
      setError(message(e));
    } finally {
      setBusy(false);
    }
  };
  return { busy, error, run };
}

/** A thread you have drafted, as drawn in the diff. */
export function PendingThreadView(props: { pending: PendingThread; discard: (entry: A.DraftEntryId) => Promise<void> }) {
  const s = () => props.pending.start;
  const action = useAction();
  return (
    <div class="inline-thread inline-thread-pending">
      <div class="inline-thread-head">
        <span class="muted">{linesLabel(s().line_start, s().line_end)}</span>
        <span class="pill pill-pending">Pending</span>
      </div>
      <div class="comment">
        <AuthorAvatar author={me()} size={24} />
        <div class="comment-main">
          <div>
            <b>
              <AuthorName author={me()} />
            </b>
          </div>
          <div class="body">
            <Markdown source={s().body} />
          </div>
        </div>
        <button
          class="button button-small"
          disabled={action.busy()}
          onClick={() => void action.run(() => props.discard(props.pending.entry))}
        >
          Discard
        </button>
      </div>
      <Show when={action.error()}>{(e) => <div class="composer-error">{e()}</div>}</Show>
    </div>
  );
}

/** A box to write a thread's first comment in. Its text is kept by the caller,
    so it survives the box being scrolled away and drawn again. */
export function Composer(props: {
  label: string;
  text: string;
  setText: (text: string) => void;
  /** Whether you already have a draft, which this comment joins. */
  drafting: boolean;
  cancel: () => void;
  submit: () => Promise<void>;
}) {
  let area!: HTMLTextAreaElement;
  const action = useAction();
  const submit = () => {
    if (props.text.trim() !== "") void action.run(props.submit);
  };
  onMount(() => area.focus({ preventScroll: true }));
  return (
    <div class="inline-thread composer">
      <div class="inline-thread-head">
        <span class="muted">{props.label}</span>
      </div>
      <div class="composer-main">
        <textarea
          ref={area}
          class="composer-text"
          placeholder="Leave a comment"
          value={props.text}
          onInput={(e) => props.setText(e.currentTarget.value)}
          onKeyDown={(e) => {
            if (e.key === "Enter" && (e.metaKey || e.ctrlKey)) {
              e.preventDefault();
              submit();
            }
          }}
        />
        <Show when={action.error()}>{(e) => <div class="composer-error">{e()}</div>}</Show>
        <div class="composer-actions">
          <span class="muted">Markdown. ⌘/Ctrl+Enter to add.</span>
          <button class="button" onClick={() => props.cancel()}>
            Cancel
          </button>
          <button
            class="button button-primary"
            disabled={action.busy() || props.text.trim() === ""}
            onClick={submit}
          >
            {props.drafting ? "Add review comment" : "Start a review"}
          </button>
        </div>
      </div>
    </div>
  );
}
