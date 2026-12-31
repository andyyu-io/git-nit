import { createMemo, createSignal, For, Show } from "solid-js";
import type * as A from "../api";
import type { ParsedFile } from "../code/diffs";
import { MarkdownEditor } from "../threads/editor";
import { useAction } from "../lib/action";
import { listen } from "../lib/listen";
import { forge } from "../lib/format";
import { UndrawnThreadView } from "../threads/pending";
import { undrawnThreads, type Drafting } from "../threads/draft";
import { ActionError, Message, RadioOption } from "../ui/ui";
import { unapplied } from "./unapplied";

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

/** What submitting does with drafted threads whose lines the latest diff doesn't have. */
const undrawnNote = (pullRequest: A.PullRequest | undefined): string =>
  pullRequest
    ? `Discard these comments before you submit: ${forge(pullRequest.forge)} takes no comment on lines its diff doesn't have.`
    : "These comments will be submitted too, but their lines aren't in the latest diff.";

/** The "Submit review" button and its panel: a comment, a verdict, and your draft
    published as one batch. The panel lists the drafted threads that the latest
    patchset's diff, of `files`, doesn't draw. It stays open while it submits,
    and after that if something was left undone. */
export function SubmitReview(props: {
  drafting: Drafting;
  files: ParsedFile[] | undefined;
  verdicts: A.Verdict[];
  pullRequest: A.PullRequest | undefined;
}) {
  const [open, setOpen] = createSignal(false);
  const [body, setBody] = createSignal("");
  const [verdict, setVerdict] = createSignal<A.Verdict>({ kind: "Comment" });
  const [undone, setUndone] = createSignal<string[]>([]);
  const action = useAction();
  let root!: HTMLDivElement;
  const toggle = () => {
    if (!action.busy()) setOpen(!open());
  };
  const outside = (e: MouseEvent) => {
    if (open() && !root.contains(e.target as Node)) toggle();
  };
  listen(document, "mousedown", outside);
  const count = () => props.drafting.entries.length;
  const undrawn = createMemo(() => undrawnThreads(props.drafting, props.files));
  const submit = () =>
    void action.run(async () => {
      const text = body().trim();
      const submitted = await props.drafting.submit({ verdict: verdict(), body: text === "" ? undefined : text });
      setBody("");
      setVerdict({ kind: "Comment" });
      setUndone(unapplied(submitted));
      if (undone().length === 0) setOpen(false);
    });
  return (
    <div class="submit-review" ref={root}>
      <button class="button button-primary" onClick={toggle}>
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
              <RadioOption
                name="verdict"
                checked={verdict().kind === v.kind}
                choose={() => setVerdict(v)}
                help={verdictHelp(v)}
              >
                <b>{verdictLabel(v)}</b>
              </RadioOption>
            )}
          </For>
          <Show when={undrawn().length > 0}>
            <div class="submit-undrawn">
              <div class="muted">{undrawnNote(props.pullRequest)}</div>
              <For each={undrawn()}>{(t) => <UndrawnThreadView pending={t} changes={props.drafting} />}</For>
            </div>
          </Show>
          <Show when={undone().length > 0}>
            <div class="submit-undone">
              <For each={undone()}>
                {(text) => (
                  <div>
                    <Message text={text} />
                  </div>
                )}
              </For>
            </div>
          </Show>
          <ActionError error={action.error()} />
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
