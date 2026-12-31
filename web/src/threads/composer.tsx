import { onMount, Show } from "solid-js";
import { MarkdownEditor } from "./editor";
import { useAction } from "../lib/action";
import type { KeptFocus } from "../lib/kept-focus";
import { ActionError } from "../ui/ui";
import { type Write, mainWrite, reviewing, type Drafting } from "./draft";

/** A box to write a thread's first comment in. Its text is kept by the caller,
    so it survives the box being scrolled away and drawn again. */
export function Composer(props: {
  label: string;
  text: string;
  setText: (text: string) => void;
  drafting: Drafting;
  cancel: () => void;
  submit: (write: Write) => Promise<void>;
  /** Takes the focus when the box is opened, and keeps it when it is drawn again. */
  focus: KeptFocus;
}) {
  let area!: HTMLTextAreaElement;
  const action = useAction();
  const submit = (write: Write) => {
    if (props.text.trim() !== "") void action.run(() => props.submit(write));
  };
  const comment = () => submit(mainWrite(props.drafting));
  const draft = () => submit(props.drafting.add);
  onMount(() => props.focus.drawn(area));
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
          submit={comment}
          submitShifted={draft}
        />
        <ActionError error={action.error()} />
        <div class="composer-actions">
          <span class="muted">Markdown. ⌘/Ctrl+Enter to {reviewing(props.drafting) ? "add" : "comment, with Shift to start a review"}.</span>
          <button class="button" onClick={() => props.cancel()}>
            Cancel
          </button>
          <Show when={!reviewing(props.drafting)}>
            <button
              class="button"
              disabled={action.busy() || props.text.trim() === ""}
              onClick={draft}
            >
              Start a review
            </button>
          </Show>
          <button
            class="button button-primary"
            disabled={action.busy() || props.text.trim() === ""}
            onClick={comment}
          >
            {reviewing(props.drafting) ? "Add review comment" : "Add single comment"}
          </button>
        </div>
      </div>
    </div>
  );
}
