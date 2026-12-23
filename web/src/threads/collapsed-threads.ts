import { createSignal, type Signal } from "solid-js";
import type * as A from "../api";

/** Whether a thread is collapsed until the reader says otherwise. */
export function startsCollapsed(state: A.ThreadState): boolean {
  switch (state.kind) {
    case "Open":
    case "Addressed":
      return false;
    case "Resolved":
      return true;
  }
}

/** Which threads are collapsed, by review and thread, kept while the page is
    open and shared by its tabs. A thread that changes state starts again, so
    one that is resolved collapses even if it was expanded before. */
const threads = new Map<string, { state: A.ThreadState["kind"]; collapsed: Signal<boolean> }>();

function collapsedSignal(t: A.Thread): Signal<boolean> {
  const key = `${t.review} ${t.n}`;
  let kept = threads.get(key);
  if (kept?.state !== t.state.kind) {
    kept = { state: t.state.kind, collapsed: createSignal(startsCollapsed(t.state)) };
    threads.set(key, kept);
  }
  return kept.collapsed;
}

export const isCollapsed = (t: A.Thread): boolean => collapsedSignal(t)[0]();

export const toggleCollapsed = (t: A.Thread): void => {
  collapsedSignal(t)[1]((c) => !c);
};
