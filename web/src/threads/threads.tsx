import { createSignal, For, onMount, Show, type JSX, type Signal } from "solid-js";
import type * as A from "../api";
import { MarkdownEditor } from "./editor";
import { currentLines } from "./anchors";
import { isCollapsed, toggleCollapsed } from "./collapsed-threads";
import { inHunks, type ParsedFile } from "../code/diffs";
import { ApiError } from "../lib/failure";
import { ago, fullTime } from "../lib/format";
import { Markdown } from "../code/markdown";
import { me } from "../lib/me";
import { AuthorAvatar, AuthorName, CollapseButton, Message, ThreadStatePill } from "../ui/ui";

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

/** Says that a thread's lines changed since it was started, if they did. */
export function AnchorPill(props: { anchor: A.Anchor }) {
  const changed = () => {
    switch (props.anchor.kind) {
      case "Current":
        return undefined;
      case "Modified":
      case "Outdated":
        return props.anchor.kind;
    }
  };
  return <Show when={changed()}>{(kind) => <span class="pill pill-changed">{kind()}</span>}</Show>;
}

/** The lines a thread was started on, where the diff no longer shows them as they were. */
function QuotedIfModified(props: { on: { anchor: A.Anchor; quoted: string; line_start: number } }) {
  return (
    <Show when={props.on.anchor.kind === "Modified"}>
      <Quoted quoted={props.on.quoted} from={props.on.line_start} />
    </Show>
  );
}

export const ThreadCollapseButton = (props: { thread: A.Thread }) => (
  <CollapseButton collapsed={isCollapsed(props.thread)} toggle={() => toggleCollapsed(props.thread)} />
);

/** A thread as drawn in the diff, under the lines it is on. */
export function InlineThread(props: { thread: A.Thread; drafting?: Drafting }) {
  const t = () => props.thread;
  return (
    <div class="inline-thread" classList={{ "thread-collapsed": isCollapsed(t()) }}>
      <div class="inline-thread-head">
        <ThreadCollapseButton thread={t()} />
        <span class="muted">
          {linesLabel(currentLines(t())?.line_start ?? t().line_start, currentLines(t())?.line_end ?? t().line_end)}
        </span>
        <span class="thread-head-end">
          <AnchorPill anchor={t().anchor} />
          <ThreadStatePill state={t().state} />
        </span>
      </div>
      <Show when={!isCollapsed(t())}>
        <QuotedIfModified on={t()} />
        <Comments comments={t().comments} />
        <ThreadFooter thread={t()} drafting={props.drafting} />
      </Show>
    </div>
  );
}

/** A thread in your draft, not yet submitted. */
export type PendingThread = { entry: A.DraftEntry; start: A.ThreadStart };

/** Writes an entry on a review. */
export type Write = (request: A.DraftRequest) => Promise<void>;

/** Whether you have started a review: what you write next joins it. */
export const reviewing = (d: Drafting) => d.entries.length > 0;

/** Your draft on a review, and how to change it. Absent where you can't
    write: a closed review. */
export type Drafting = {
  review: A.ReviewId;
  entries: readonly A.DraftEntry[];
  /** Adds an entry to the draft. */
  add: Write;
  /** Adds an entry and submits the draft at once: for when it is empty. If
      submitting fails, the entry stays in the draft. */
  publish: Write;
  /** Replaces an entry's text. */
  edit: (entry: A.DraftEntryId, body: string) => Promise<void>;
  discard: (entry: A.DraftEntryId) => Promise<void>;
  /** Publishes the draft as one batch. */
  submit: (request: A.BatchRequest) => Promise<A.Submitted>;
};

/** The new threads of a draft. */
export function pendingThreads(d: Drafting): PendingThread[] {
  return d.entries.flatMap((e) =>
    e.action.kind === "Start_thread" ? [{ entry: e, start: e.action.value }] : [],
  );
}

/** The new threads of a draft that the latest patchset's diff doesn't draw:
    outdated ones, and once its files are read, those whose last line isn't in
    a hunk. */
export function undrawnThreads(d: Drafting, files: readonly ParsedFile[] | undefined): PendingThread[] {
  return pendingThreads(d).filter(({ start }) => {
    const at = currentLines(start);
    return at === undefined || (files !== undefined && !inHunks(files, at.path, start.side, at.line_end));
  });
}

/** The lines a thread was started on, as they were then. */
export function Quoted(props: { quoted: string; from: number }) {
  const lines = () => props.quoted.replace(/\n$/, "").split("\n");
  return (
    <div class="quoted">
      <For each={lines()}>
        {(l, i) => (
          <div class="quoted-line">
            <span class="no">{props.from + i()}</span>
            <span class="text">{l}</span>
          </div>
        )}
      </For>
    </div>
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

/** The new text of each draft entry being edited, kept like a reply's;
    undefined while it isn't being edited. An id can be used again once its
    entry is gone, so the key has when it was drafted too. */
const editTexts = new Map<string, Signal<string | undefined>>();

function editText(e: A.DraftEntry) {
  const key = `${e.id} ${e.drafted_at}`;
  let text = editTexts.get(key);
  if (!text) {
    text = createSignal<string>();
    editTexts.set(key, text);
  }
  return text;
}

/** The text, unless it is blank. */
const written = (text: string | undefined) => (text === undefined || text.trim() === "" ? undefined : text);

/** Under a thread: your drafted replies and changes to it, and a box to write
    more. What you write is published at once unless you have started a review,
    which it then joins. */
export function ThreadFooter(props: { thread: A.Thread; drafting?: Drafting }) {
  return (
    <Show when={props.drafting}>
      {(d) => {
        const mine = () => d().entries.filter((e) => entryThread(e) === props.thread.n);
        const changing = () => mine().some((e) => e.action.kind === "Set_state");
        const [text, setText] = replyText(d().review, props.thread.n);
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
              <Show when={action.error()}>{(e) => <div class="composer-error"><Message text={e()} /></div>}</Show>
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
                        {moveLabel(state)}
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

/** A reply or state change in your draft, as drawn in its thread. */
function PendingEntry(props: { entry: A.DraftEntry; drafting: Drafting }) {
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
    <PendingComment class="comment-pending" entry={props.entry} body={what().body} drafting={props.drafting}>
      <span class="pill pill-pending">Pending</span>
      <Show when={what().change}>{(s) => <span class="pending-change">{moveLabel(s())}</span>}</Show>
    </PendingComment>
  );
}

/** A comment in your draft, with buttons to edit and discard its entry. Its
    children follow your name. */
function PendingComment(props: {
  class?: string;
  entry: A.DraftEntry;
  body: string | undefined;
  drafting: Drafting;
  children?: JSX.Element;
}) {
  const [text, setText] = editText(props.entry);
  const action = useAction();
  let area: HTMLTextAreaElement | undefined;
  const edit = () => {
    setText(props.body ?? "");
    area?.focus({ preventScroll: true });
  };
  const save = () => {
    const body = written(text());
    if (body === undefined) return;
    void action.run(async () => {
      await props.drafting.edit(props.entry.id, body);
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
          when={text() !== undefined}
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
        <Show when={action.error()}>{(e) => <div class="composer-error"><Message text={e()} /></div>}</Show>
      </div>
      <Show when={text() === undefined}>
        <div class="comment-actions">
          <button class="button button-small" disabled={action.busy()} onClick={edit}>
            Edit
          </button>
          <button
            class="button button-small"
            disabled={action.busy()}
            onClick={() => void action.run(() => props.drafting.discard(props.entry.id))}
          >
            Discard
          </button>
        </div>
      </Show>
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
export function PendingThreadView(props: { pending: PendingThread; drafting: Drafting }) {
  const s = () => props.pending.start;
  return (
    <div class="inline-thread inline-thread-pending">
      <div class="inline-thread-head">
        <span class="muted">
          {linesLabel(currentLines(s())?.line_start ?? s().line_start, currentLines(s())?.line_end ?? s().line_end)}
        </span>
        <span class="thread-head-end">
          <AnchorPill anchor={s().anchor} />
          <span class="pill pill-pending">Pending</span>
        </span>
      </div>
      <QuotedIfModified on={s()} />
      <PendingComment entry={props.pending.entry} body={s().body} drafting={props.drafting} />
    </div>
  );
}

/** A thread you have drafted that the diff doesn't draw, with the lines it was drafted on. */
export function UndrawnThreadView(props: { pending: PendingThread; drafting: Drafting }) {
  const s = () => props.pending.start;
  return (
    <div class="inline-thread inline-thread-pending">
      <div class="inline-thread-head">
        <code class="thread-path">
          {s().path}
          <span class="muted">:{s().line_start === s().line_end ? s().line_start : `${s().line_start}–${s().line_end}`}</span>
        </code>
        <AnchorPill anchor={s().anchor} />
      </div>
      <Quoted quoted={s().quoted} from={s().line_start} />
      <PendingComment entry={props.pending.entry} body={s().body} drafting={props.drafting} />
    </div>
  );
}

/** A box to write a thread's first comment in. Its text is kept by the caller,
    so it survives the box being scrolled away and drawn again. */
export function Composer(props: {
  label: string;
  text: string;
  setText: (text: string) => void;
  drafting: Drafting;
  cancel: () => void;
  submit: (write: Write) => Promise<void>;
}) {
  let area!: HTMLTextAreaElement;
  const action = useAction();
  const submit = (write: Write) => {
    if (props.text.trim() !== "") void action.run(() => props.submit(write));
  };
  const add = () => submit(props.drafting.add);
  onMount(() => area.focus({ preventScroll: true }));
  return (
    <div class="inline-thread composer">
      <div class="inline-thread-head">
        <span class="muted">{props.label}</span>
      </div>
      <div class="composer-main">
        <MarkdownEditor
          ref={(el) => (area = el)}
          class="composer-text"
          placeholder="Leave a comment"
          value={props.text}
          onInput={(t) => props.setText(t)}
          submit={add}
        />
        <Show when={action.error()}>{(e) => <div class="composer-error"><Message text={e()} /></div>}</Show>
        <div class="composer-actions">
          <span class="muted">Markdown. ⌘/Ctrl+Enter to {reviewing(props.drafting) ? "add" : "start a review"}.</span>
          <button class="button" onClick={() => props.cancel()}>
            Cancel
          </button>
          <Show when={!reviewing(props.drafting)}>
            <button
              class="button"
              disabled={action.busy() || props.text.trim() === ""}
              onClick={() => submit(props.drafting.publish)}
            >
              Add single comment
            </button>
          </Show>
          <button
            class="button button-primary"
            disabled={action.busy() || props.text.trim() === ""}
            onClick={add}
          >
            {reviewing(props.drafting) ? "Add review comment" : "Start a review"}
          </button>
        </div>
      </div>
    </div>
  );
}
