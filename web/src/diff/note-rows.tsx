import { Match, Show, Switch, type ParentProps } from "solid-js";
import type * as A from "../api";
import type { DiffMode, Span } from "./diff-rows";
import { Composer } from "../threads/composer";
import { InlineThread } from "../threads/inline-thread";
import { linesLabel } from "../threads/comments";
import { PendingThreadView } from "../threads/pending";
import type { PendingThread } from "../threads/draft";
import { useDiff } from "./diff-context";

/** Something under its lines: across the row when unified, in its side's half when split. */
export function NoteRow(props: ParentProps<{ side: A.Side; mode: DiffMode }>) {
  return (
    <Switch>
      <Match when={props.mode === "unified"}>
        <div class="thread-row">{props.children}</div>
      </Match>
      <Match when={props.mode === "split"}>
        <div class="thread-row thread-row-split">
          <div class="thread-half">
            <Show when={props.side.kind === "Old"}>{props.children}</Show>
          </div>
          <div class="thread-half">
            <Show when={props.side.kind === "New"}>{props.children}</Show>
          </div>
        </div>
      </Match>
    </Switch>
  );
}

/** A published thread in the diff, with your draft on it where you can write. */
export function ThreadInDiff(props: { thread: A.Thread }) {
  const { commenting } = useDiff();
  return <InlineThread thread={props.thread} drafting={commenting()?.drafting} />;
}

/** Absent once threads can't be started, though its row may be drawn a moment longer. */
export function PendingRow(props: { pending: PendingThread }) {
  const { commenting } = useDiff();
  return <Show when={commenting()}>{(c) => <PendingThreadView pending={props.pending} changes={c().drafting} />}</Show>;
}

/** Absent as {@link PendingRow} is. */
export function ComposerRow(props: { span: Span }) {
  const { commenting } = useDiff();
  return (
    <Show when={commenting()}>
      {(c) => (
        <Composer
          label={linesLabel(props.span.first, props.span.last)}
          text={c().text()}
          setText={(text) => c().setText(text)}
          drafting={c().drafting}
          cancel={() => c().cancel()}
          submit={(write) => c().submit(props.span, write)}
          focus={c().focus}
        />
      )}
    </Show>
  );
}
