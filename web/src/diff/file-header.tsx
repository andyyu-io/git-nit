import { Show } from "solid-js";
import { filePath, type ParsedFile } from "../code/diffs";
import { statusLabel } from "../lib/format";
import { anchor } from "../lib/links";
import { CollapseButton, CopyButton, DiffStat, MoreMenu } from "../ui/ui";
import { useDiff } from "./diff-context";

export function FileHeader(props: { parsed: ParsedFile; index: number; collapsed: boolean; toggle: () => void }) {
  const f = () => props.parsed.file;
  const { viewing, threadsLeft, pageOf } = useDiff();
  /** The threads that collapsing the file hides. */
  const hidden = () => (props.collapsed ? threadsLeft(props.index) : 0);
  const renamed = () => f().status.kind === "Renamed" || f().status.kind === "Copied";
  return (
    <div class={props.collapsed ? "file-header file-header-collapsed" : "file-header"}>
      <CollapseButton collapsed={props.collapsed} toggle={props.toggle} />
      <span class={`status-chip status-${f().status.kind.toLowerCase()}`}>{statusLabel(f().status)}</span>
      <code class="file-path">
        <Show when={renamed()}>
          <span class="muted">{f().old?.path} → </span>
        </Show>
        <a href={anchor({ path: filePath(f()) })} bool:noscroll={true}>
          {filePath(f())}
        </a>
      </code>
      <CopyButton text={filePath(f())} title="Copy the path" />
      <Show when={f().generated}>
        <span class="muted">Generated</span>
      </Show>
      <Show when={hidden() > 0}>
        <span class="file-threads">{hidden() === 1 ? "1 unresolved thread" : `${hidden()} unresolved threads`}</span>
      </Show>
      <span class="file-header-end">
        <DiffStat additions={props.parsed.additions} deletions={props.parsed.deletions} />
        <Show when={viewing()}>
          {(v) => (
            <label class={v().viewed(props.index) ? "viewed viewed-on" : "viewed"}>
              <input
                type="checkbox"
                checked={v().viewed(props.index)}
                onChange={(e) => v().set(props.index, e.currentTarget.checked)}
              />
              Viewed
            </label>
          )}
        </Show>
        <Show when={pageOf(props.index)}>
          {(page) => (
            <MoreMenu title="More for this file">
              <a href={page()}>View file</a>
            </MoreMenu>
          )}
        </Show>
      </span>
    </div>
  );
}
