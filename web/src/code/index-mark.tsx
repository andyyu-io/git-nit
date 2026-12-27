import { createSignal, createUniqueId, For, onCleanup, Show } from "solid-js";
import type * as A from "../api";
import { elapsed } from "../lib/format";
import { A as Link } from "@solidjs/router";
import { hasLog, words, type Words } from "./index-state";
import * as links from "../lib/links";
import { useAction } from "../lib/action";
import { ActionError, CopyButton, Message } from "../ui/ui";
import type { Heard } from "./index-follower";

/** Says whether the names of a commit can be clicked, and if not, why, with a
    button to try again if indexing it failed. It links to the commit's index log
    when there is one to read, unless it is `onLog`, the log's own page. */
export function IndexMark(props: { heard: Heard | undefined; onLog?: boolean; note?: string }) {
  const log = ({ commit, state }: Heard) => (!props.onLog && hasLog(state) ? links.indexLog(commit) : undefined);
  const retry = ({ state, retry }: Heard) => (state.kind === "Failed" ? retry : undefined);
  return (
    <Show when={props.heard}>
      {(heard) => (
        <Mark words={words(heard().state)} log={log(heard())} retry={retry(heard())} note={props.note} />
      )}
    </Show>
  );
}

function Retry(props: { retry: () => Promise<void> }) {
  const action = useAction();
  return (
    <>
      <button
        class="button button-small index-retry"
        disabled={action.busy()}
        onClick={() => void action.run(props.retry)}
      >
        Retry
      </button>
      <ActionError error={action.error()} />
    </>
  );
}

/** How long it is since a time, counting up. */
function Elapsed(props: { since: A.Time }) {
  const [now, setNow] = createSignal(Date.now());
  const timer = window.setInterval(() => setNow(Date.now()), 1000);
  onCleanup(() => window.clearInterval(timer));
  return <> {elapsed(props.since, now())}</>;
}

/** What the mark says is shown while the pointer or the focus is on it, until
    Escape hides it. */
function Mark(props: { words: Words; log?: string; retry?: () => Promise<void>; note?: string }) {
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
        class={`index-button index-${props.words.tone}`}
        aria-describedby={details}
        onClick={() => setFocused(true)}
      >
        {props.words.label}
        <Show when={props.words.since}>{(since) => <Elapsed since={since()} />}</Show>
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
                    <dd>{fact.kind === "code" ? <code>{fact.value}</code> : <Message text={fact.value} />}</dd>
                  </>
                )}
              </For>
            </dl>
          </Show>
          <Show when={props.retry}>{(retry) => <Retry retry={retry()} />}</Show>
          <Show when={props.log}>{(log) => <Link href={log()}>View log</Link>}</Show>
          <Show when={props.note}>{(note) => <span class="muted">{note()}</span>}</Show>
        </div>
      </div>
    </div>
  );
}
