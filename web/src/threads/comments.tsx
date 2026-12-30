import { For, Show } from "solid-js";
import type * as A from "../api";
import { currentLines } from "./anchors";
import { isCollapsed, toggleCollapsed } from "./collapsed-threads";
import { Markdown } from "../code/markdown";
import { Ago, AuthorAvatar, AuthorName, CollapseButton } from "../ui/ui";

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
              <Ago time={c.created_at} class="muted" />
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

/** "3" or "3–5". */
const lineNumbers = (start: number, end: number) => (start === end ? `${start}` : `${start}–${end}`);

/** "Line 3" or "Lines 3–5". */
export const linesLabel = (start: number, end: number) =>
  `${start === end ? "Line" : "Lines"} ${lineNumbers(start, end)}`;

type OnLines = { path: string; line_start: number; line_end: number };

/** The lines a thread is on in the latest patchset, or was started on if it is outdated. */
export function currentLabel(t: OnLines & { anchor: A.Anchor }): string {
  const { line_start, line_end } = currentLines(t) ?? t;
  return linesLabel(line_start, line_end);
}

/** The file and lines a thread was started on. */
export function ThreadPath(props: { of: OnLines }) {
  return (
    <code class="thread-path">
      {props.of.path}
      <span class="muted">:{lineNumbers(props.of.line_start, props.of.line_end)}</span>
    </code>
  );
}

/** A thread's number in its review, as the CLI takes it. */
export const ThreadNumber = (props: { n: A.ThreadNo }) => (
  <span class="thread-number muted" title={`Thread ${props.n}`}>
    #{props.n}
  </span>
);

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
export function QuotedIfModified(props: { on: { anchor: A.Anchor; quoted: string; line_start: number } }) {
  return (
    <Show when={props.on.anchor.kind === "Modified"}>
      <Quoted quoted={props.on.quoted} from={props.on.line_start} />
    </Show>
  );
}

export const ThreadCollapseButton = (props: { thread: A.Thread }) => (
  <CollapseButton collapsed={isCollapsed(props.thread)} toggle={() => toggleCollapsed(props.thread)} />
);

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
