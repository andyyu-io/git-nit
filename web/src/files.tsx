import { createEffect, createMemo, createSignal, For, Match, on, onCleanup, onMount, Show, Switch } from "solid-js";
import { createWindowVirtualizer } from "@tanstack/solid-virtual";
import { A as Link, useLocation, useSearchParams } from "@solidjs/router";
import type * as A from "./api";
import { blobText } from "./blobs";
import {
  expand,
  filePath,
  gaps,
  items,
  split,
  splitLines,
  statusLabel,
  type Expand,
  type Expansion,
  type GapIndex,
  type Item,
  type Line,
  type ParsedFile,
  type Segment,
  type SplitItem,
} from "./diffs";
import { captureClass, highlights, type Highlights, type Run } from "./highlight";
import { ChevronIcon, ExpandAllIcon, ExpandDownIcon, ExpandUpIcon } from "./icons";
import { useReview } from "./review-page";
import { DiffStat } from "./ui";

/** One row of the diff as it is drawn: every row has a fixed height, so the
    virtualizer never measures. */
type Row =
  | { kind: "file"; parsed: ParsedFile; index: number; collapsed: boolean }
  | { kind: "hunk"; header: string; file: number; gap: GapIndex; expand: Expand[] }
  | { kind: "tail"; file: number; gap: GapIndex; expand: Expand[] }
  | { kind: "line"; line: Line; file: number }
  | { kind: "pair"; pair: Extract<SplitItem, { kind: "pair" }>; file: number }
  | { kind: "note"; text: string }
  | { kind: "end"; collapsed: boolean };

function rowHeight(row: Row): number {
  switch (row.kind) {
    case "file":
      return 42;
    case "hunk":
      return row.expand.length > 1 ? 40 : 28;
    case "tail":
      return 28;
    case "line":
    case "pair":
      return 20;
    case "note":
      return 40;
    case "end":
      return 16;
  }
}

/** The file a row belongs to, by index, if it is one file's. */
function rowFile(row: Row): number | undefined {
  switch (row.kind) {
    case "file":
      return row.index;
    case "hunk":
    case "tail":
    case "line":
    case "pair":
      return row.file;
    case "note":
    case "end":
      return undefined;
  }
}

/** How the diff is drawn: one column of lines, or the old side beside the new. */
export type DiffMode = "unified" | "split";

/** The mode a link asks for with ?diff=; unified when it doesn't say. */
function diffMode(param: string | string[] | undefined): DiffMode {
  switch (param) {
    case "split":
      return "split";
    case undefined:
    case "unified":
      return "unified";
    default:
      console.warn("unknown diff mode in the URL", param);
      return "unified";
  }
}

function splitRow(item: SplitItem, file: number): Row {
  switch (item.kind) {
    case "hunk":
      return { ...item, file };
    case "tail":
      return { ...item, file };
    case "pair":
      return { kind: "pair", pair: item, file };
  }
}

function itemRow(item: Item, file: number): Row {
  switch (item.kind) {
    case "hunk":
      return { ...item, file };
    case "tail":
      return { ...item, file };
    case "line":
      return { kind: "line", line: item.line, file };
  }
}

/** What's known of a file beyond its diff: its new side's lines, once
    fetched, and which of its gaps are expanded. */
type Context = { lines?: readonly string[]; expansion: Expansion };

function textRows(p: ParsedFile, index: number, context: Context, mode: DiffMode): Row[] {
  const its = items(p.hunks, context.lines, context.expansion);
  switch (mode) {
    case "unified":
      return its.map((item) => itemRow(item, index));
    case "split":
      return split(its).map((item) => splitRow(item, index));
  }
}

function contentRows(p: ParsedFile, index: number, context: Context, mode: DiffMode): Row[] {
  const f = p.file;
  switch (f.changes.kind) {
    case "Binary":
      return [{ kind: "note", text: "Binary file not shown." }];
    case "Text":
      if (p.hunks.length === 0) return [{ kind: "note", text: noLinesNote(f) }];
      return textRows(p, index, context, mode);
  }
}

function noLinesNote(f: A.FileDiff): string {
  switch (f.status.kind) {
    case "Renamed":
      return "File renamed without changes.";
    case "Copied":
      return "File copied without changes.";
    case "Added":
      return "Empty file added.";
    case "Deleted":
      return "Empty file deleted.";
    case "Modified":
    case "Type_changed":
      return "File mode changed.";
  }
}

type Layout = { rows: Row[]; fileRows: number[]; fileTops: number[] };

/** The rows of the diff, with collapsed files drawn as their header alone;
    and where each file's header is, by row and by offset. */
function layout(
  files: ParsedFile[],
  collapsed: ReadonlySet<number>,
  content: (p: ParsedFile, index: number) => Row[],
): Layout {
  const rows: Row[] = [];
  const fileRows: number[] = [];
  const fileTops: number[] = [];
  let top = 0;
  const push = (r: Row) => {
    rows.push(r);
    top += rowHeight(r);
  };
  files.forEach((parsed, index) => {
    const isCollapsed = collapsed.has(index);
    fileRows.push(rows.length);
    fileTops.push(top);
    push({ kind: "file", parsed, index, collapsed: isCollapsed });
    if (!isCollapsed) content(parsed, index).forEach(push);
    push({ kind: "end", collapsed: isCollapsed });
  });
  return { rows, fileRows, fileTops };
}

export function Files() {
  const { diff, files } = useReview();
  return (
    <>
      <Show when={diff.error}>
        <p class="error">{String(diff.error)}</p>
      </Show>
      <Show when={files()}>{(fs) => <DiffView files={fs()} />}</Show>
    </>
  );
}

function splitPath(path: string): { dir: string; name: string } {
  const i = path.lastIndexOf("/");
  return i < 0 ? { dir: "", name: path } : { dir: path.slice(0, i + 1), name: path.slice(i + 1) };
}

function DiffView(props: { files: ParsedFile[] }) {
  const [collapsed, setCollapsed] = createSignal<ReadonlySet<number>>(new Set());
  const [filter, setFilter] = createSignal("");
  const [active, setActive] = createSignal(0);
  const [lines, setLines] = createSignal<ReadonlyMap<A.BlobId, readonly string[]>>(new Map());
  const [expanded, setExpanded] = createSignal<ReadonlyMap<ParsedFile, Expansion>>(new Map());
  const noExpansion: Expansion = new Map();
  /** Each file's rows, kept until what they're made from changes, so
      expanding one file doesn't rebuild the others. */
  const [search] = useSearchParams();
  const mode = () => diffMode(search.diff);
  const built = new WeakMap<ParsedFile, { context: Context; mode: DiffMode; rows: Row[] }>();
  const content = (p: ParsedFile, index: number): Row[] => {
    const blob = contextBlob(p);
    const context: Context = {
      lines: blob === undefined ? undefined : lines().get(blob),
      expansion: expanded().get(p) ?? noExpansion,
    };
    const b = built.get(p);
    if (b && b.mode === mode() && b.context.lines === context.lines && b.context.expansion === context.expansion)
      return b.rows;
    const rows = contentRows(p, index, context, mode());
    built.set(p, { context, mode: mode(), rows });
    return rows;
  };
  const view = createMemo(() => layout(props.files, collapsed(), content));
  const loading = new Map<A.BlobId, Promise<readonly string[] | undefined>>();
  /** The lines of the file's new side, fetched once; undefined when it has
      no gaps to expand or its text can't be fetched. */
  const linesOf = (p: ParsedFile): Promise<readonly string[] | undefined> => {
    const blob = contextBlob(p);
    if (!blob) return Promise.resolve(undefined);
    let l = loading.get(blob);
    if (!l) {
      l = blobText(blob).then(
        (text) => {
          const ls = splitLines(text);
          setLines((m) => new Map(m).set(blob, ls));
          return ls;
        },
        (err: unknown) => {
          console.warn("no text to expand", blob, err);
          loading.delete(blob);
          return undefined;
        },
      );
      loading.set(blob, l);
    }
    return l;
  };
  const expandGap = async (index: number, gap: GapIndex, how: Expand) => {
    const p = props.files[index]!;
    const ls = await linesOf(p);
    if (!ls) return;
    const g = gaps(p.hunks, ls)[gap];
    if (!g) throw new Error(`${filePath(p.file)} has no gap ${gap}`);
    setExpanded((m) => new Map(m).set(p, expand(m.get(p) ?? noExpansion, gap, g, how)));
  };
  const [colours, setColours] = createSignal<ReadonlyMap<number, FileColours>>(new Map());
  const asked = new Set<number>();
  const colour = (index: number) => {
    if (asked.has(index)) return;
    asked.add(index);
    const f = props.files[index]!.file;
    void Promise.all([f.old && highlights(f.old), f.new_ && highlights(f.new_)]).then(([old, new_]) => {
      if (old || new_) setColours((m) => new Map(m).set(index, { old, new_ }));
    });
  };
  let list!: HTMLDivElement;
  const [margin, setMargin] = createSignal(0);
  const virtualizer = createWindowVirtualizer({
    get count() {
      return view().rows.length;
    },
    estimateSize: (i) => rowHeight(view().rows[i]!),
    get scrollMargin() {
      return margin();
    },
    overscan: 30,
  });
  const track = () => {
    const at = window.scrollY - margin() + 120;
    const tops = view().fileTops;
    let lo = 0;
    let hi = tops.length - 1;
    while (lo < hi) {
      const mid = (lo + hi + 1) >> 1;
      if (tops[mid]! <= at) lo = mid;
      else hi = mid - 1;
    }
    setActive(lo);
  };
  onMount(() => {
    setMargin(list.getBoundingClientRect().top + window.scrollY);
    window.addEventListener("scroll", track, { passive: true });
    onCleanup(() => window.removeEventListener("scroll", track));
  });
  createEffect(on(view, () => virtualizer.measure(), { defer: true }));
  createEffect(() => {
    for (const item of virtualizer.getVirtualItems()) {
      const row = view().rows[item.index];
      const index = row && rowFile(row);
      if (index === undefined) continue;
      colour(index);
      void linesOf(props.files[index]!);
    }
  });
  const toggle = (index: number) =>
    setCollapsed((c) => {
      const next = new Set(c);
      if (!next.delete(index)) next.add(index);
      return next;
    });
  const allCollapsed = () => collapsed().size === props.files.length;
  const toggleAll = () => setCollapsed(allCollapsed() ? new Set<number>() : new Set(props.files.map((_, i) => i)));
  const goTo = (index: number) => {
    const row = view().fileRows[index];
    if (row !== undefined) virtualizer.scrollToIndex(row, { align: "start" });
  };
  const shown = () =>
    props.files
      .map((p, index) => ({ p, index }))
      .filter(({ p }) => filePath(p.file).toLowerCase().includes(filter().toLowerCase()));
  return (
    <div class="files">
      <nav class="file-tree">
        <input
          class="filter"
          placeholder="Filter files…"
          value={filter()}
          onInput={(e) => setFilter(e.currentTarget.value)}
        />
        <div class="tree-items">
          <For each={shown()}>
            {({ p, index }) => {
              const path = splitPath(filePath(p.file));
              return (
                <button
                  class={`tree-item ${active() === index ? "tree-active" : ""}`}
                  onClick={() => goTo(index)}
                  title={filePath(p.file)}
                >
                  <span class={`status-letter status-${p.file.status.kind.toLowerCase()}`}>
                    {statusLabel(p.file.status).slice(0, 1)}
                  </span>
                  <span class="tree-path">
                    <span class="tree-name">{path.name}</span>
                    <span class="tree-dir">{path.dir}</span>
                  </span>
                </button>
              );
            }}
          </For>
        </div>
      </nav>
      <div class="diff-column">
        <div class="diff-toolbar">
          <span>
            <b>{props.files.length}</b> {props.files.length === 1 ? "file" : "files"} changed
          </span>
          <span class="diff-toolbar-end">
            <ModeSwitch mode={mode()} />
            <button class="button" onClick={toggleAll}>
              {allCollapsed() ? "Expand all" : "Collapse all"}
            </button>
          </span>
        </div>
        <div class={`diff diff-${mode()}`} ref={list}>
          <Show when={props.files.length === 0}>
            <div class="blank">
              <h2>No changes</h2>
              <p class="muted">The two sides of this revision are the same.</p>
            </div>
          </Show>
          <div style={{ height: `${virtualizer.getTotalSize()}px`, position: "relative" }}>
            <For each={virtualizer.getVirtualItems()}>
              {(item) => (
                <div
                  class="row"
                  style={{
                    transform: `translateY(${item.start - virtualizer.options.scrollMargin}px)`,
                    height: `${item.size}px`,
                  }}
                >
                  <Show when={view().rows[item.index]} keyed>
                    {(row) => <RowView row={row} toggle={toggle} expand={expandGap} colours={colours()} />}
                  </Show>
                </div>
              )}
            </For>
          </div>
        </div>
      </div>
    </div>
  );
}

/** The highlights of a file's two sides, where its language has a grammar. */
type FileColours = { old?: Highlights; new_?: Highlights };

/** The blob whose lines fill a file's gaps: its new side, where it has an old
    side too and so can have unchanged lines the diff leaves out. */
function contextBlob(p: ParsedFile): A.BlobId | undefined {
  const f = p.file;
  if (f.changes.kind === "Binary" || p.hunks.length === 0 || !f.old || !f.new_) return undefined;
  return f.new_.blob;
}

type ExpandGap = (file: number, gap: GapIndex, how: Expand) => void;

function RowView(props: {
  row: Row;
  toggle: (i: number) => void;
  expand: ExpandGap;
  colours: ReadonlyMap<number, FileColours>;
}) {
  return (
    <Switch>
      <Match when={props.row.kind === "file" && props.row}>
        {(r) => <FileHeader parsed={r().parsed} collapsed={r().collapsed} toggle={() => props.toggle(r().index)} />}
      </Match>
      <Match when={props.row.kind === "hunk" && props.row}>
        {(r) => (
          <div class="line hunk">
            <ExpandButtons expand={r().expand} onExpand={(how) => props.expand(r().file, r().gap, how)} />
            <span class="text">{r().header}</span>
          </div>
        )}
      </Match>
      <Match when={props.row.kind === "tail" && props.row}>
        {(r) => (
          <div class="line hunk">
            <ExpandButtons expand={r().expand} onExpand={(how) => props.expand(r().file, r().gap, how)} />
            <span class="text" />
          </div>
        )}
      </Match>
      <Match when={props.row.kind === "line" && props.row}>
        {(r) => <LineView line={r().line} colours={props.colours.get(r().file)} />}
      </Match>
      <Match when={props.row.kind === "pair" && props.row}>
        {(r) => <PairView pair={r().pair} colours={props.colours.get(r().file)} />}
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

function ExpandButtons(props: { expand: Expand[]; onExpand: (how: Expand) => void }) {
  return (
    <span class="hunk-gutter">
      <For each={props.expand}>
        {(how) => (
          <button class="expand" title={expandTitle(how)} onClick={() => props.onExpand(how)}>
            <ExpandIcon how={how} />
          </button>
        )}
      </For>
    </span>
  );
}

function ModeSwitch(props: { mode: DiffMode }) {
  const location = useLocation();
  const href = (m: DiffMode) => {
    const q = new URLSearchParams(location.search);
    switch (m) {
      case "unified":
        q.delete("diff");
        break;
      case "split":
        q.set("diff", "split");
        break;
    }
    const s = q.toString();
    return s ? `${location.pathname}?${s}` : location.pathname;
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

function FileHeader(props: { parsed: ParsedFile; collapsed: boolean; toggle: () => void }) {
  const f = () => props.parsed.file;
  const renamed = () => f().status.kind === "Renamed" || f().status.kind === "Copied";
  return (
    <div class={props.collapsed ? "file-header file-header-collapsed" : "file-header"}>
      <button
        class={props.collapsed ? "collapse collapse-closed" : "collapse"}
        onClick={() => props.toggle()}
        title={props.collapsed ? "Expand" : "Collapse"}
      >
        <ChevronIcon />
      </button>
      <span class={`status-chip status-${f().status.kind.toLowerCase()}`}>{statusLabel(f().status)}</span>
      <code class="file-path">
        <Show when={renamed()}>
          <span class="muted">{f().old?.path} → </span>
        </Show>
        {filePath(f())}
      </code>
      <span class="file-header-end">
        <DiffStat additions={props.parsed.additions} deletions={props.parsed.deletions} />
      </span>
    </div>
  );
}

type Piece = { text: string; class?: string; changed: boolean };

/** Cuts a line where either its syntax runs or its changed words begin or end. */
function pieces(text: string, runs: Run[] | undefined, names: string[], segments: Segment[] | undefined): Piece[] {
  const cuts = new Set<number>([0, text.length]);
  for (const [s, e] of runs ?? []) cuts.add(Math.min(s, text.length)).add(Math.min(e, text.length));
  const changed: [number, number][] = [];
  let at = 0;
  for (const s of segments ?? []) {
    if (s.changed) changed.push([at, at + s.text.length]);
    at += s.text.length;
    cuts.add(at);
  }
  const points = [...cuts].sort((a, b) => a - b);
  const out: Piece[] = [];
  for (let i = 0; i + 1 < points.length; i++) {
    const s = points[i]!;
    const e = points[i + 1]!;
    if (s === e) continue;
    const run = runs?.find(([rs, re]) => rs <= s && e <= re);
    out.push({
      text: text.slice(s, e),
      class: run && captureClass(names[run[2]]!),
      changed: changed.some(([cs, ce]) => cs <= s && e <= ce),
    });
  }
  return out;
}

function Text(props: { text: string; segments?: Segment[]; highlights?: Highlights; line?: number }) {
  const runs = () => (props.highlights && props.line !== undefined ? props.highlights.lines[props.line - 1] : undefined);
  return (
    <span class="text">
      <Show when={runs() || props.segments} fallback={props.text}>
        <For each={pieces(props.text, runs(), props.highlights?.names ?? [], props.segments)}>
          {(p) => {
            const inner = p.class ? <span class={p.class}>{p.text}</span> : p.text;
            return p.changed ? <mark>{inner}</mark> : inner;
          }}
        </For>
      </Show>
    </span>
  );
}

function LineView(props: { line: Line; colours?: FileColours }) {
  const l = props.line;
  switch (l.type) {
    case "normal":
      return (
        <div class="line">
          <span class="no">{l.old}</span>
          <span class="no">{l.new_}</span>
          <span class="marker" />
          <Text text={l.text} highlights={props.colours?.new_} line={l.new_} />
        </div>
      );
    case "add":
      return (
        <div class="line added">
          <span class="no" />
          <span class="no">{l.new_}</span>
          <span class="marker">+</span>
          <Text text={l.text} segments={l.segments} highlights={props.colours?.new_} line={l.new_} />
        </div>
      );
    case "del":
      return (
        <div class="line deleted">
          <span class="no">{l.old}</span>
          <span class="no" />
          <span class="marker">−</span>
          <Text text={l.text} segments={l.segments} highlights={props.colours?.old} line={l.old} />
        </div>
      );
  }
}

function Half(props: { line?: Line; side: "old" | "new"; colours?: FileColours }) {
  return (
    <Show when={props.line} fallback={<span class="half half-empty" />}>
      {(l) => <HalfLine line={l()} side={props.side} colours={props.colours} />}
    </Show>
  );
}

function HalfLine(props: { line: Line; side: "old" | "new"; colours?: FileColours }) {
  const l = props.line;
  switch (l.type) {
    case "normal": {
      const [no, highlights] = props.side === "old" ? [l.old, props.colours?.old] : [l.new_, props.colours?.new_];
      return (
        <span class="half">
          <span class="no">{no}</span>
          <span class="marker" />
          <Text text={l.text} highlights={highlights} line={no} />
        </span>
      );
    }
    case "add":
      return (
        <span class="half added">
          <span class="no">{l.new_}</span>
          <span class="marker">+</span>
          <Text text={l.text} segments={l.segments} highlights={props.colours?.new_} line={l.new_} />
        </span>
      );
    case "del":
      return (
        <span class="half deleted">
          <span class="no">{l.old}</span>
          <span class="marker">−</span>
          <Text text={l.text} segments={l.segments} highlights={props.colours?.old} line={l.old} />
        </span>
      );
  }
}

function PairView(props: { pair: Extract<SplitItem, { kind: "pair" }>; colours?: FileColours }) {
  return (
    <div class="line split-line">
      <Half line={props.pair.old} side="old" colours={props.colours} />
      <Half line={props.pair.new_} side="new" colours={props.colours} />
    </div>
  );
}
