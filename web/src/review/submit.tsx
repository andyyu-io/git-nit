import { createMemo, createSignal, For, onCleanup, onMount, Show } from "solid-js";
import type * as A from "../api";
import type { ParsedFile } from "../code/diffs";
import { MarkdownEditor } from "../threads/editor";
import { threadState } from "../lib/format";
import { UndrawnThreadView, undrawnThreads, useAction, type Drafting } from "../threads/threads";
import { Message } from "../ui/ui";

function verdictLabel(v: A.Verdict): string {
  switch (v.kind) {
    case "Comment":
      return "Comment";
    case "Approve":
      return "Approve";
    case "Request_changes":
      return "Request changes";
  }
}

function verdictHelp(v: A.Verdict): string {
  switch (v.kind) {
    case "Comment":
      return "Publish your comments without a verdict.";
    case "Approve":
      return "Approve the review.";
    case "Request_changes":
      return "Ask for changes before it is approved.";
  }
}

/** A change that couldn't be applied at submit, as the panel reports it. */
function conflictText(c: A.ConflictingChange): string {
  return `Thread ${c.thread}: ${c.conflicted_with.name} moved it to ${threadState(c.found).toLowerCase()}, so it wasn't made ${threadState(c.wanted).toLowerCase()}. Its comment was posted.`;
}

/** The "Submit review" button and its panel: a note, a verdict, and your draft
    published as one batch. The panel lists the drafted threads that the latest
    patchset's diff, of `files`, doesn't draw. */
export function SubmitReview(props: { drafting: Drafting; files: ParsedFile[] | undefined; verdicts: A.Verdict[] }) {
  const [open, setOpen] = createSignal(false);
  const [body, setBody] = createSignal("");
  const [verdict, setVerdict] = createSignal<A.Verdict>({ kind: "Comment" });
  const [conflicts, setConflicts] = createSignal<A.ConflictingChange[]>([]);
  const action = useAction();
  let root!: HTMLDivElement;
  const outside = (e: MouseEvent) => {
    if (open() && !root.contains(e.target as Node)) setOpen(false);
  };
  onMount(() => {
    document.addEventListener("mousedown", outside);
    onCleanup(() => document.removeEventListener("mousedown", outside));
  });
  const count = () => props.drafting.entries.length;
  const undrawn = createMemo(() => undrawnThreads(props.drafting, props.files));
  const submit = () =>
    void action.run(async () => {
      const text = body().trim();
      const submitted = await props.drafting.submit({ verdict: verdict(), body: text === "" ? undefined : text });
      setBody("");
      setVerdict({ kind: "Comment" });
      setConflicts(submitted.conflicts);
      if (submitted.conflicts.length === 0) setOpen(false);
    });
  return (
    <div class="submit-review" ref={root}>
      <button class="button button-primary" onClick={() => setOpen(!open())}>
        Submit review
        <Show when={count() > 0}>
          <span class="submit-count">{count()}</span>
        </Show>
      </button>
      <Show when={open()}>
        <div class="submit-panel">
          <div class="submit-title">Finish your review</div>
          <MarkdownEditor
            class="composer-text"
            placeholder="Leave a comment on the review as a whole"
            value={body()}
            onInput={setBody}
            submit={submit}
          />
          <For each={props.verdicts}>
            {(v) => (
              <label class="verdict-option">
                <input
                  type="radio"
                  name="verdict"
                  checked={verdict().kind === v.kind}
                  onChange={() => setVerdict(v)}
                />
                <span>
                  <b>{verdictLabel(v)}</b>
                  <span class="muted">{verdictHelp(v)}</span>
                </span>
              </label>
            )}
          </For>
          <Show when={undrawn().length > 0}>
            <div class="submit-undrawn">
              <div class="muted">These comments will be submitted too, but their lines aren't in the latest diff.</div>
              <For each={undrawn()}>{(t) => <UndrawnThreadView pending={t} drafting={props.drafting} />}</For>
            </div>
          </Show>
          <Show when={conflicts().length > 0}>
            <div class="submit-conflicts">
              <For each={conflicts()}>{(c) => <div>{conflictText(c)}</div>}</For>
            </div>
          </Show>
          <Show when={action.error()}>{(e) => <div class="composer-error"><Message text={e()} /></div>}</Show>
          <div class="composer-actions">
            <span class="muted">
              {count() === 1 ? "1 pending entry" : `${count()} pending entries`}
            </span>
            <button class="button button-primary" disabled={action.busy()} onClick={submit}>
              Submit review
            </button>
          </div>
        </div>
      </Show>
    </div>
  );
}
