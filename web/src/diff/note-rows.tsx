import { Match, Show, Switch, type ParentProps } from "solid-js";
import type * as A from "../api";
import type { DiffMode, Span } from "./diff-rows";
import { Composer } from "../threads/composer";
import { InlineThread } from "../threads/inline-thread";
import { linesLabel } from "../threads/comments";
import { PendingThreadView } from "../threads/pending";
import type { PendingThread } from "../threads/draft";
import { useDiff, type Commenting } from "./diff-context";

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

function useCommenting(): () => Commenting {
  const { commenting } = useDiff();
  return () => {
    const now = commenting();
    if (!now) throw new Error("a drafted thread or comment box in a diff that can't start threads");
    return now;
  };
}

/** A published thread in the diff, with your draft on it where you can write. */
export function ThreadInDiff(props: { thread: A.Thread }) {
  const { commenting } = useDiff();
  return <InlineThread thread={props.thread} drafting={commenting()?.drafting} />;
}

export function PendingRow(props: { pending: PendingThread }) {
  const c = useCommenting();
  return <PendingThreadView pending={props.pending} drafting={c().drafting} />;
}

export function ComposerRow(props: { span: Span }) {
  const c = useCommenting();
  return (
    <Composer
      label={linesLabel(props.span.first, props.span.last)}
      text={c().text()}
      setText={(text) => c().setText(text)}
      drafting={c().drafting}
      cancel={() => c().cancel()}
      submit={(write) => c().submit(props.span, write)}
      focus={c().focus}
    />
  );
}
