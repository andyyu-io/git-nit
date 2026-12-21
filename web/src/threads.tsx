import { createSignal, For, onMount, Show } from "solid-js";
import type * as A from "./api";
import { ApiError } from "./failure";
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

/** Where a thread's lines are in the latest revision, unless it is outdated. */
export function currentLines(t: A.Thread): A.CurrentLines | undefined {
  switch (t.anchor.kind) {
    case "Current":
      return t.anchor.value;
    case "Outdated":
      return undefined;
  }
}

/** A thread as drawn in the diff, under the lines it is on. */
export function InlineThread(props: { thread: A.Thread; drafting?: Drafting }) {
  const t = () => props.thread;
  return (
    <div class="inline-thread">
      <div class="inline-thread-head">
        <span class="muted">
          {linesLabel(currentLines(t())?.line_start ?? t().line_start, currentLines(t())?.line_end ?? t().line_end)}
        </span>
        <ThreadStatePill state={t().state} />
      </div>
      <Comments comments={t().comments} />
      <ThreadFooter thread={t()} drafting={props.drafting} />
    </div>
  );
}

/** A thread in your draft, not yet submitted. */
export type PendingThread = { entry: A.DraftEntryId; start: A.ThreadStart };

/** Your draft on a review, and how to change it. Absent where you can't
    write: a closed review. */
export type Drafting = {
  review: A.ReviewId;
  /** The latest revision: new threads drafted on it are drawn in its diff. */
  latest: A.RevisionNo;
  entries: readonly A.DraftEntry[];
  add: (request: A.DraftRequest) => Promise<void>;
  discard: (entry: A.DraftEntryId) => Promise<void>;
  /** Publishes the draft as one batch. */
  submit: (request: A.BatchRequest) => Promise<A.Submitted>;
};

/** The new threads of a draft that were drafted on the latest revision. */
export function pendingThreads(d: Drafting): PendingThread[] {
  return d.entries.flatMap((e) =>
    e.action.kind === "Start_thread" && e.revision === d.latest ? [{ entry: e.id, start: e.action.value }] : [],
  );
}

/** The thread a draft entry acts on, if it acts on a published one. */
function entryThread(e: A.DraftEntry): A.ThreadNo | undefined {
  switch (e.action.kind) {
    case "Start_thread":
      return undefined;
    case "Reply":
      return e.action.value.thread;
    case "Set_state":
      return e.action.value.thread;
  }
}

/** What moving a thread to a state is called. */
export function moveLabel(s: A.ThreadState): string {
  switch (s.kind) {
    case "Open":
      return "Reopen";
    case "Addressed":
      return "Mark addressed";
    case "Resolved":
      return "Resolve";
  }
}

/** The text of each thread's reply box, by review and thread, kept while the
    page is open so it survives the box being scrolled away. */
const replyTexts = new Map<string, ReturnType<typeof createSignal<string>>>();

function replyText(review: A.ReviewId, thread: A.ThreadNo) {
  const key = `${review} ${thread}`;
  let text = replyTexts.get(key);
  if (!text) {
    text = createSignal("");
    replyTexts.set(key, text);
  }
  return text;
}

/** Under a thread: your drafted replies and changes to it, and a box to draft
    more. */
export function ThreadFooter(props: { thread: A.Thread; drafting?: Drafting }) {
  return (
    <Show when={props.drafting}>
      {(d) => {
        const mine = () => d().entries.filter((e) => entryThread(e) === props.thread.n);
        const changing = () => mine().some((e) => e.action.kind === "Set_state");
        const [text, setText] = replyText(d().review, props.thread.n);
        const action = useAction();
        const body = () => (text().trim() === "" ? undefined : text());
        const draft = (request: A.DraftRequest) =>
          void action.run(async () => {
            await d().add(request);
            setText("");
          });
        const reply = () => {
          const b = body();
          if (b !== undefined) draft({ kind: "Reply", value: { thread: props.thread.n, body: b } });
        };
        return (
          <>
            <For each={mine()}>{(e) => <PendingEntry entry={e} discard={d().discard} />}</For>
            <div class="thread-footer">
              <textarea
                class="reply-text"
                classList={{ "reply-text-open": text() !== "" }}
                placeholder="Reply…"
                value={text()}
                onInput={(e) => setText(e.currentTarget.value)}
                onKeyDown={(e) => {
                  if (e.key === "Enter" && (e.metaKey || e.ctrlKey)) {
                    e.preventDefault();
                    reply();
                  }
                }}
              />
              <Show when={action.error()}>{(e) => <div class="composer-error">{e()}</div>}</Show>
              <div class="reply-actions">
                <Show when={!changing()}>
                  <For each={props.thread.valid_transitions}>
                    {(state) => (
                      <button
                        class="button"
                        disabled={action.busy()}
                        title={body() ? "Draft this change with your reply" : "Draft this change"}
                        onClick={() =>
                          draft({ kind: "Set_state", value: { thread: props.thread.n, state, body: body() } })
                        }
                      >
                        {moveLabel(state)}
                      </button>
                    )}
                  </For>
                </Show>
                <button class="button button-primary" disabled={action.busy() || body() === undefined} onClick={reply}>
                  Reply
                </button>
              </div>
            </div>
          </>
        );
      }}
    </Show>
  );
}

/** A reply or state change in your draft, as drawn in its thread. */
function PendingEntry(props: { entry: A.DraftEntry; discard: (entry: A.DraftEntryId) => Promise<void> }) {
  const action = useAction();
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
    <div class="comment comment-pending">
      <AuthorAvatar author={me()} size={24} />
      <div class="comment-main">
        <div>
          <b>
            <AuthorName author={me()} />
          </b>{" "}
          <span class="pill pill-pending">Pending</span>
          <Show when={what().change}>{(s) => <span class="pending-change">{moveLabel(s())}</span>}</Show>
        </div>
        <Show when={what().body}>
          {(b) => (
            <div class="body">
              <Markdown source={b()} />
            </div>
          )}
        </Show>
        <Show when={action.error()}>{(e) => <div class="composer-error">{e()}</div>}</Show>
      </div>
      <button
        class="button button-small"
        disabled={action.busy()}
        onClick={() => void action.run(() => props.discard(props.entry.id))}
      >
        Discard
      </button>
    </div>
  );
}

export const message = (e: unknown) => (e instanceof ApiError || e instanceof Error ? e.message : String(e));

/** Runs an action from a button: one at a time, keeping its error to show. */
export function useAction() {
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
