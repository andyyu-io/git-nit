import { For, Match, Switch } from "solid-js";
import { oldSide, newSide, isTarget, isTargetHalf, type Row, type DiffMode, type Target } from "./diff-rows";
import type { Expand, Step } from "../code/gaps";
import { ExpandAllIcon, ExpandDownIcon, ExpandUpIcon } from "../ui/icons";
import { PeekView } from "../code/peek-view";
import { useDiff } from "./diff-context";
import { standing, type FileColours, LineView, PairView } from "./line-view";
import { NoteRow, ThreadInDiff, PendingRow, ComposerRow } from "./note-rows";
import { FileHeader } from "./file-header";

type ExpandGap = (file: number, step: Step) => void;

export function RowView(props: {
  row: Row;
  toggle: (i: number) => void;
  expand: ExpandGap;
  colours: (file: number) => FileColours | undefined;
  target: Target | undefined;
  flashed: Target | undefined;
  mode: DiffMode;
}) {
  const { peek } = useDiff();
  return (
    <Switch>
      <Match when={props.row.kind === "file" && props.row}>
        {(r) => (
          <FileHeader
            parsed={r().parsed}
            index={r().index}
            collapsed={r().collapsed}
            toggle={() => props.toggle(r().index)}
          />
        )}
      </Match>
      <Match when={(props.row.kind === "hunk" || props.row.kind === "tail") && props.row}>
        {(r) => <HunkRow row={r()} expand={props.expand} />}
      </Match>
      <Match when={props.row.kind === "line" && props.row}>
        {(r) => (
          <LineView
            line={r().line}
            file={r().file}
            path={r().path}
            colours={props.colours(r().file)}
            standing={standing((t) => isTarget(r(), t), props.target, props.flashed)}
          />
        )}
      </Match>
      <Match when={props.row.kind === "pair" && props.row}>
        {(r) => (
          <PairView
            pair={r().pair}
            file={r().file}
            path={r().path}
            colours={props.colours(r().file)}
            standing={{
              old: standing((t) => isTargetHalf(r().pair.old, oldSide, r().file, t), props.target, props.flashed),
              new_: standing((t) => isTargetHalf(r().pair.new_, newSide, r().file, t), props.target, props.flashed),
            }}
          />
        )}
      </Match>
      <Match when={props.row.kind === "thread" && props.row}>
        {(r) => (
          <NoteRow side={r().thread.side} mode={props.mode}>
            <ThreadInDiff thread={r().thread} />
          </NoteRow>
        )}
      </Match>
      <Match when={props.row.kind === "pending" && props.row}>
        {(r) => (
          <NoteRow side={r().pending.start.side} mode={props.mode}>
            <PendingRow pending={r().pending} />
          </NoteRow>
        )}
      </Match>
      <Match when={props.row.kind === "composer" && props.row}>
        {(r) => (
          <NoteRow side={r().span.side} mode={props.mode}>
            <ComposerRow span={r().span} />
          </NoteRow>
        )}
      </Match>
      <Match when={props.row.kind === "peek"}>
        <PeekView peek={peek} />
      </Match>
      <Match when={props.row.kind === "note" && props.row}>{(r) => <div class="note">{r().text}</div>}</Match>
      <Match when={props.row.kind === "end" && props.row}>
        {(r) => <div class={r().collapsed ? "file-end" : "file-end file-end-cap"} />}
      </Match>
    </Switch>
  );
}

function expandTitle(how: Expand): string {
  switch (how) {
    case "up":
      return "Expand up";
    case "down":
      return "Expand down";
    case "all":
      return "Expand all";
  }
}

function ExpandIcon(props: { how: Expand }) {
  switch (props.how) {
    case "up":
      return <ExpandUpIcon />;
    case "down":
      return <ExpandDownIcon />;
    case "all":
      return <ExpandAllIcon />;
  }
}

type ExpandableRow = Extract<Row, { kind: "hunk" | "tail" }>;

/** A hunk's header, or the controls for hidden lines that no hunk follows. */
function HunkRow(props: { row: ExpandableRow; expand: ExpandGap }) {
  const header = () => {
    switch (props.row.kind) {
      case "hunk":
        return props.row.header;
      case "tail":
        return undefined;
    }
  };
  return (
    <div class="line hunk">
      <ExpandButtons row={props.row} expand={props.expand} />
      <span class="text">{header()}</span>
    </div>
  );
}

function ExpandButtons(props: { row: ExpandableRow; expand: ExpandGap }) {
  const press = (how: Expand) => props.expand(props.row.file, { gap: props.row.gap, hidden: props.row.hidden, how });
  return (
    <span class="hunk-gutter">
      <For each={props.row.expand}>
        {(how) => (
          <button class="expand" title={expandTitle(how)} onClick={() => press(how)}>
            <ExpandIcon how={how} />
          </button>
        )}
      </For>
    </span>
  );
}
