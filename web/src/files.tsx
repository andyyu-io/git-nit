import { createEffect, createMemo, createSignal, For, Match, onCleanup, onMount, Show, Switch } from "solid-js";
import { createWindowVirtualizer } from "@tanstack/solid-virtual";
import type * as A from "./api";
import { filePath, statusLabel, type Line, type ParsedFile, type Segment } from "./diffs";
import { captureClass, highlights, type Highlights } from "./highlight";
import { ChevronIcon } from "./icons";
import { useReview } from "./review-page";
import { DiffStat } from "./ui";

/** One row of the diff as it is drawn: every row has a fixed height, so the
    virtualizer never measures. */
type Row =
  | { kind: "file"; parsed: ParsedFile; index: number; collapsed: boolean }
  | { kind: "hunk"; header: string }
  | { kind: "line"; line: Line; file: number }
  | { kind: "note"; text: string }
  | { kind: "end"; collapsed: boolean };

function rowHeight(row: Row): number {
  switch (row.kind) {
    case "file":
      return 42;
    case "hunk":
      return 28;
    case "line":
      return 20;
    case "note":
      return 40;
    case "end":
      return 16;
  }
}

function contentRows(p: ParsedFile, index: number): Row[] {
  const f = p.file;
  switch (f.changes.kind) {
    case "Binary":
      return [{ kind: "note", text: "Binary file not shown." }];
    case "Text":
      if (p.hunks.length === 0) return [{ kind: "note", text: noLinesNote(f) }];
      return p.hunks.flatMap((h): Row[] => [
        { kind: "hunk", header: h.header },
        ...h.lines.map((line): Row => ({ kind: "line", line, file: index })),
      ]);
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
function layout(files: ParsedFile[], collapsed: ReadonlySet<number>): Layout {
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
    if (!isCollapsed) contentRows(parsed, index).forEach(push);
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
  const view = createMemo(() => layout(props.files, collapsed()));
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
  createEffect(() => {
    for (const item of virtualizer.getVirtualItems()) {
      const row = view().rows[item.index];
      if (row?.kind === "file") colour(row.index);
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
          <button class="button" onClick={toggleAll}>
            {allCollapsed() ? "Expand all" : "Collapse all"}
          </button>
        </div>
        <div class="diff" ref={list}>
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
                  <RowView row={view().rows[item.index]!} toggle={toggle} colours={colours()} />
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

function RowView(props: { row: Row; toggle: (i: number) => void; colours: ReadonlyMap<number, FileColours> }) {
  return (
    <Switch>
      <Match when={props.row.kind === "file" && props.row}>
        {(r) => <FileHeader parsed={r().parsed} collapsed={r().collapsed} toggle={() => props.toggle(r().index)} />}
      </Match>
      <Match when={props.row.kind === "hunk" && props.row}>
        {(r) => (
          <div class="line hunk">
            <span class="hunk-gutter" />
            <span class="text">{r().header}</span>
          </div>
        )}
      </Match>
      <Match when={props.row.kind === "line" && props.row}>
        {(r) => <LineView line={r().line} colours={props.colours.get(r().file)} />}
      </Match>
      <Match when={props.row.kind === "note" && props.row}>{(r) => <div class="note">{r().text}</div>}</Match>
      <Match when={props.row.kind === "end" && props.row}>
        {(r) => <div class={r().collapsed ? "file-end" : "file-end file-end-cap"} />}
      </Match>
    </Switch>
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

type Run = [start: number, end: number, name: number];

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
