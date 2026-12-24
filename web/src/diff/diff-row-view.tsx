import { createContext, For, Match, Show, Switch, useContext, type ParentProps } from "solid-js";
import type * as A from "../api";
import {
  oldSide,
  newSide,
  isPicked,
  isTarget,
  isTargetHalf,
  type Row,
  type DiffMode,
  type Span,
  type Target,
} from "./diff-rows";
import {
  filePath,
  lineNo,
  statusLabel,
  type Expand,
  type Line,
  type ParsedFile,
  type SplitItem,
  type Step,
} from "../code/diffs";
import type { Highlights } from "../highlight/highlight";
import { ExpandAllIcon, ExpandDownIcon, ExpandUpIcon, PlusIcon } from "../ui/icons";
import { anchor, type LineName, type LineRef } from "../lib/links";
import type { Spot } from "../code/names";
import type { Peek } from "../code/peek";
import { PeekView } from "../code/peek-view";
import { pointing } from "../code/pointing";
import { Text } from "../code/text";
import { Composer } from "../threads/composer";
import { InlineThread } from "../threads/inline-thread";
import { linesLabel } from "../threads/comments";
import { PendingThreadView } from "../threads/pending";
import type { Drafting, Write, PendingThread } from "../threads/draft";
import { CollapseButton, DiffStat } from "../ui/ui";

/** How lines of the diff start threads, where they can. */
export type Commenting = {
  /** Starts picking lines at one, from its comment button. */
  begin: (file: number, side: A.Side, line: number) => void;
  /** The pointer is over a line, or over one half of a split line. */
  over: (file: number, line: Line, side?: A.Side) => void;
  /** The lines picked, or those the comment box is for. */
  picked: () => Span | undefined;
  text: () => string;
  setText: (text: string) => void;
  cancel: () => void;
  submit: (span: Span, write: Write) => Promise<void>;
  drafting: Drafting;
};

/** Read through a function: a provider's value is read once, and whether the
    diff can start threads, and the draft, change while it is shown. */
export const CommentingContext = createContext<() => Commenting | undefined>(() => undefined);

/** Ticking files viewed, by their place in the diff; absent where the diff doesn't offer it. */
export type FileViewing = { viewed: (file: number) => boolean; set: (file: number, viewed: boolean) => void };

export const ViewingContext = createContext<() => FileViewing | undefined>(() => undefined);

/** What the names of a diff's lines need: the commit, path and line that a line
    on one side of a file is, its name on the page, and the peek to show them in. */
export type Names = {
  spotOf: (file: number, side: A.Side, line: number) => Spot;
  nameOf: (file: number, side: A.Side, line: number) => LineName;
  peek: Peek;
};

export const NamesContext = createContext<Names>();

function useNames(): Names {
  const names = useContext(NamesContext);
  if (!names) throw new Error("a line of a diff drawn outside one");
  return names;
}

/** How a line stands out: as the one the URL names, and for a moment once gone to. */
type Standing = "plain" | "target" | "flashed";

function standing(isAt: (t: Target | undefined) => boolean, target: Target | undefined, flashed: Target | undefined) {
  if (isAt(flashed)) return "flashed";
  return isAt(target) ? "target" : "plain";
}

function standingClass(s: Standing): string | undefined {
  switch (s) {
    case "plain":
      return undefined;
    case "target":
      return "line-target";
    case "flashed":
      return "line-target line-flash";
  }
}

/** Something under its lines: across the row when unified, in its side's half when split. */
function NoteRow(props: ParentProps<{ side: A.Side; mode: DiffMode }>) {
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
  const c = useContext(CommentingContext);
  return () => {
    const now = c();
    if (!now) throw new Error("a drafted thread or comment box in a diff that can't start threads");
    return now;
  };
}

/** A published thread in the diff, with your draft on it where you can write. */
function ThreadInDiff(props: { thread: A.Thread }) {
  const c = useContext(CommentingContext);
  return <InlineThread thread={props.thread} drafting={c()?.drafting} />;
}

function PendingRow(props: { pending: PendingThread }) {
  const c = useCommenting();
  return <PendingThreadView pending={props.pending} drafting={c().drafting} />;
}

function ComposerRow(props: { span: Span }) {
  const c = useCommenting();
  return (
    <Composer
      label={linesLabel(props.span.first, props.span.last)}
      text={c().text()}
      setText={(text) => c().setText(text)}
      drafting={c().drafting}
      cancel={() => c().cancel()}
      submit={(write) => c().submit(props.span, write)}
    />
  );
}

/** The button on a line that starts a thread on it; drag from it to pick more lines. */
function AddComment(props: { file: number; side: A.Side; line: number }) {
  const c = useContext(CommentingContext);
  return (
    <Show when={c()}>
      {(c) => (
        <button
          class="add-comment"
          title="Comment on this line; drag to pick more"
          onMouseDown={(e) => {
            if (e.button !== 0) return;
            e.preventDefault();
            c().begin(props.file, props.side, props.line);
          }}
        >
          <PlusIcon />
        </button>
      )}
    </Show>
  );
}

/** The highlights of a file's two sides, where its language has a grammar. */
export type FileColours = { old?: Highlights; new_?: Highlights };

type ExpandGap = (file: number, step: Step) => void;

export function RowView(props: {
  row: Row;
  toggle: (i: number) => void;
  expand: ExpandGap;
  colours: ReadonlyMap<number, FileColours>;
  target: Target | undefined;
  flashed: Target | undefined;
  mode: DiffMode;
}) {
  const { peek } = useNames();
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
      <Match when={props.row.kind === "hunk" && props.row}>
        {(r) => (
          <div class="line hunk">
            <ExpandButtons row={r()} expand={props.expand} />
            <span class="text">{r().header}</span>
          </div>
        )}
      </Match>
      <Match when={props.row.kind === "tail" && props.row}>
        {(r) => (
          <div class="line hunk">
            <ExpandButtons row={r()} expand={props.expand} />
            <span class="text" />
          </div>
        )}
      </Match>
      <Match when={props.row.kind === "line" && props.row}>
        {(r) => (
          <LineView
            line={r().line}
            file={r().file}
            path={r().path}
            colours={props.colours.get(r().file)}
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
            colours={props.colours.get(r().file)}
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

function ExpandButtons(props: { row: Extract<Row, { kind: "hunk" | "tail" }>; expand: ExpandGap }) {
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

function FileHeader(props: { parsed: ParsedFile; index: number; collapsed: boolean; toggle: () => void }) {
  const f = () => props.parsed.file;
  const viewing = useContext(ViewingContext);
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
      </span>
    </div>
  );
}

/** The text of a line on one side of a file, whose names can be clicked. */
function Code(props: { line: Line; file: number; side: A.Side; colours?: FileColours }) {
  const { spotOf, nameOf, peek } = useNames();
  const highlights = () => {
    switch (props.side.kind) {
      case "Old":
        return props.colours?.old;
      case "New":
        return props.colours?.new_;
    }
  };
  const no = () => lineNo(props.line, props.side)!;
  const name = () => nameOf(props.file, props.side, no());
  return (
    <Text
      text={props.line.text}
      segments={props.line.type === "normal" ? undefined : props.line.segments}
      highlights={highlights()}
      line={no()}
      open={peek.nameIn(name())}
      pointing={pointing(
        () => spotOf(props.file, props.side, no()),
        (e, at) => peek.click(e, at, name()),
      )}
    />
  );
}

/** A line's number, linking to the line. */
function LineNo(props: { path: string; side: LineRef["side"]; line: number }) {
  return (
    <a class="no" href={anchor({ path: props.path, line: { side: props.side, line: props.line } })} bool:noscroll={true}>
      {props.line}
    </a>
  );
}

/** The side and number a unified line's comment button starts a thread on:
    the new side, unless the line is only on the old. */
function commentOn(l: Line): { side: A.Side; line: number } {
  switch (l.type) {
    case "normal":
    case "add":
      return { side: newSide, line: l.new_ };
    case "del":
      return { side: oldSide, line: l.old };
  }
}

function LineView(props: { line: Line; file: number; path: string; colours?: FileColours; standing: Standing }) {
  const l = props.line;
  const c = useContext(CommentingContext);
  const picked = () => isPicked(c()?.picked(), props.file, l);
  const cls = (base: string) => [base, standingClass(props.standing), picked() && "line-picked"].filter(Boolean).join(" ");
  const at = commentOn(l);
  const button = <AddComment file={props.file} side={at.side} line={at.line} />;
  const over = () => c()?.over(props.file, l);
  switch (l.type) {
    case "normal":
      return (
        <div class={cls("line")} onMouseEnter={over}>
          <LineNo path={props.path} side={oldSide} line={l.old} />
          <LineNo path={props.path} side={newSide} line={l.new_} />
          <span class="marker">{button}</span>
          <Code line={l} file={props.file} side={newSide} colours={props.colours} />
        </div>
      );
    case "add":
      return (
        <div class={cls("line added")} onMouseEnter={over}>
          <span class="no" />
          <LineNo path={props.path} side={newSide} line={l.new_} />
          <span class="marker">+{button}</span>
          <Code line={l} file={props.file} side={newSide} colours={props.colours} />
        </div>
      );
    case "del":
      return (
        <div class={cls("line deleted")} onMouseEnter={over}>
          <LineNo path={props.path} side={oldSide} line={l.old} />
          <span class="no" />
          <span class="marker">−{button}</span>
          <Code line={l} file={props.file} side={oldSide} colours={props.colours} />
        </div>
      );
  }
}

type HalfProps = { side: "old" | "new"; file: number; path: string; colours?: FileColours; standing: Standing };

function Half(props: HalfProps & { line?: Line }) {
  return (
    <Show when={props.line} fallback={<span class="half half-empty" />}>
      {(l) => <HalfLine {...props} line={l()} />}
    </Show>
  );
}

function HalfLine(props: HalfProps & { line: Line }) {
  const l = props.line;
  const c = useContext(CommentingContext);
  const side = props.side === "old" ? oldSide : newSide;
  const picked = () => isPicked(c()?.picked(), props.file, l, side);
  const cls = (base: string) => [base, standingClass(props.standing), picked() && "line-picked"].filter(Boolean).join(" ");
  const over = () => c()?.over(props.file, l, side);
  const no = lineNo(l, side)!;
  const button = <AddComment file={props.file} side={side} line={no} />;
  switch (l.type) {
    case "normal":
      return (
        <span class={cls("half")} onMouseEnter={over}>
          <LineNo path={props.path} side={side} line={no} />
          <span class="marker">{button}</span>
          <Code line={l} file={props.file} side={side} colours={props.colours} />
        </span>
      );
    case "add":
      return (
        <span class={cls("half added")} onMouseEnter={over}>
          <LineNo path={props.path} side={newSide} line={l.new_} />
          <span class="marker">+{button}</span>
          <Code line={l} file={props.file} side={newSide} colours={props.colours} />
        </span>
      );
    case "del":
      return (
        <span class={cls("half deleted")} onMouseEnter={over}>
          <LineNo path={props.path} side={oldSide} line={l.old} />
          <span class="marker">−{button}</span>
          <Code line={l} file={props.file} side={oldSide} colours={props.colours} />
        </span>
      );
  }
}

function PairView(props: {
  pair: Extract<SplitItem, { kind: "pair" }>;
  file: number;
  path: string;
  colours?: FileColours;
  standing: { old: Standing; new_: Standing };
}) {
  return (
    <div class="line split-line">
      <Half
        line={props.pair.old}
        side="old"
        file={props.file}
        path={props.path}
        colours={props.colours}
        standing={props.standing.old}
      />
      <Half
        line={props.pair.new_}
        side="new"
        file={props.file}
        path={props.path}
        colours={props.colours}
        standing={props.standing.new_}
      />
    </div>
  );
}
