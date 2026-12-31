import { Show } from "solid-js";
import type * as A from "../api";
import { isCollapsed } from "./collapsed-threads";
import { ThreadStatePill } from "../ui/ui";
import { AnchorPill, Comments, currentLabel, QuotedIfModified, ThreadCollapseButton, ThreadNumber } from "./comments";
import type { Drafting } from "./draft";
import { ThreadFooter } from "./thread-footer";

/** A thread as drawn in the diff, under the lines it is on. */
export function InlineThread(props: { thread: A.Thread; drafting?: Drafting }) {
  const t = () => props.thread;
  return (
    <div class="inline-thread" classList={{ "thread-collapsed": isCollapsed(t()) }}>
      <div class="inline-thread-head">
        <ThreadCollapseButton thread={t()} />
        <span class="muted">{currentLabel(t())}</span>
        <span class="thread-head-end">
          <ThreadNumber n={t().n} />
          <AnchorPill anchor={t().anchor} />
          <ThreadStatePill state={t().state} />
        </span>
      </div>
      <Show when={!isCollapsed(t())}>
        <QuotedIfModified on={t()} snapshot={t().snapshot} />
        <Comments comments={t().comments} />
        <ThreadFooter thread={t()} drafting={props.drafting} />
      </Show>
    </div>
  );
}
