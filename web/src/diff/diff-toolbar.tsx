import { Show } from "solid-js";
import { A as Link, useLocation } from "@solidjs/router";
import { IndexMark } from "../code/index-mark";
import type { Heard } from "../code/index-follower";
import { withParam } from "../lib/links";
import type { createCollapsedFiles } from "./collapsed-files";
import type { DiffMode } from "./diff-rows";
import type { createViewedFiles } from "./viewed-files";

/** Above a diff: how much it changes and how much of that is viewed, and how it is drawn. */
export function DiffToolbar(props: {
  /** How many files it has. */
  files: number;
  index: Heard | undefined;
  /** What to add to what the index mark says. */
  indexNote: string | undefined;
  viewed: ReturnType<typeof createViewedFiles>;
  collapsed: ReturnType<typeof createCollapsedFiles>;
  mode: DiffMode;
}) {
  return (
    <div class="diff-toolbar">
      <span class="diff-toolbar-start">
        <span>
          <b>{props.files}</b> {props.files === 1 ? "file" : "files"} changed
        </span>
        <IndexMark state={props.index?.state} commit={props.index?.commit} note={props.indexNote} />
      </span>
      <span class="diff-toolbar-end">
        <Show when={props.viewed.ticks()}>
          <span class="viewed-count">
            <b>{props.viewed.count()}</b> / {props.files} files viewed
          </span>
        </Show>
        <ModeSwitch mode={props.mode} />
        <button class="button" onClick={() => props.collapsed.toggleAll()}>
          {props.collapsed.all() ? "Expand all" : "Collapse all"}
        </button>
      </span>
    </div>
  );
}

function ModeSwitch(props: { mode: DiffMode }) {
  const location = useLocation();
  const href = (m: DiffMode) => {
    switch (m) {
      case "unified":
        return withParam(location, "diff", undefined);
      case "split":
        return withParam(location, "diff", "split");
    }
  };
  const option = (m: DiffMode, label: string) => (
    <Link href={href(m)} class={props.mode === m ? "segment segment-active" : "segment"}>
      {label}
    </Link>
  );
  return (
    <span class="segmented">
      {option("unified", "Unified")}
      {option("split", "Split")}
    </span>
  );
}
