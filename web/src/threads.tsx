import { For, Show } from "solid-js";
import type * as A from "./api";
import { ago, fullTime } from "./format";
import { Markdown } from "./markdown";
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

/** A thread as drawn in the diff, under the lines it is on. */
export function InlineThread(props: { thread: A.Thread }) {
  const t = () => props.thread;
  return (
    <div class="inline-thread">
      <div class="inline-thread-head">
        <span class="muted">
          {t().line_start === t().line_end
            ? `Line ${t().line_start}`
            : `Lines ${t().line_start}–${t().line_end}`}
        </span>
        <ThreadStatePill state={t().state} />
      </div>
      <Comments comments={t().comments} />
    </div>
  );
}
