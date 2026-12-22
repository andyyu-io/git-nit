import { createSignal, createUniqueId, For, Show } from "solid-js";
import type * as A from "./api";
import { BracesIcon } from "./icons";
import { words, type Words } from "./index-state";
import { CopyButton } from "./ui";

/** Says whether the names of a commit can be clicked, and if not, why.
    Nothing for a project that doesn't say how to index it. */
export function IndexMark(props: { state: A.IndexState | undefined; note?: string }) {
  return (
    <Show when={props.state && words(props.state)}>{(w) => <Mark words={w()} note={props.note} />}</Show>
  );
}

/** What the mark says is shown while the pointer or the focus is on it, until
    Escape hides it. */
function Mark(props: { words: Words; note?: string }) {
  const [pointed, setPointed] = createSignal(false);
  const [focused, setFocused] = createSignal(false);
  const details = createUniqueId();
  let element!: HTMLDivElement;
  const hide = () => {
    setPointed(false);
    setFocused(false);
  };
  return (
    <div
      ref={element}
      class="index-mark"
      onMouseEnter={() => setPointed(true)}
      onMouseLeave={() => setPointed(false)}
      onFocusIn={() => setFocused(true)}
      onFocusOut={(e) => {
        if (!(e.relatedTarget instanceof Node && element.contains(e.relatedTarget))) setFocused(false);
      }}
      onKeyDown={(e) => {
        if (e.key !== "Escape" || !(pointed() || focused())) return;
        e.preventDefault();
        hide();
      }}
    >
      <button
        class={`index-button index-${props.words.look}`}
        aria-label={`Code index: ${props.words.name}`}
        aria-describedby={details}
        onClick={() => setFocused(true)}
      >
        <BracesIcon look={props.words.look} />
      </button>
      <div class="index-details" classList={{ "index-details-shown": pointed() || focused() }}>
        <div class="index-card">
          <span id={details}>{props.words.sentence}</span>
          <Show when={props.words.run}>
            {(run) => (
              <span class="index-run">
                <code>{run()}</code>
                <CopyButton text={run()} title="Copy the command" />
              </span>
            )}
          </Show>
          <Show when={props.words.facts.length > 0}>
            <dl class="index-facts">
              <For each={props.words.facts}>
                {(fact) => (
                  <>
                    <dt>{fact.name}</dt>
                    <dd>{fact.value}</dd>
                  </>
                )}
              </For>
            </dl>
          </Show>
          <Show when={props.note}>{(note) => <span class="muted">{note()}</span>}</Show>
        </div>
      </div>
    </div>
  );
}
