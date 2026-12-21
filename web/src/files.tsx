import {
  createContext,
  createEffect,
  createMemo,
  createSignal,
  For,
  Match,
  on,
  onCleanup,
  onMount,
  Show,
  Switch,
  useContext,
} from "solid-js";
import { createWindowVirtualizer } from "@tanstack/solid-virtual";
import { A as Link, useLocation, useNavigate, useSearchParams } from "@solidjs/router";
import type * as A from "./api";
import { blobText } from "./blobs";
import {
  expand,
  expandTo,
  filePath,
  gapAt,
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
import { captureClass, syntax, type Run, type Syntax } from "./highlight";
import { ChevronIcon, ExpandAllIcon, ExpandDownIcon, ExpandUpIcon, FileStatusIcon, FolderIcon } from "./icons";
import { useActions } from "./keymap";
import { anchor, parseAnchor, type LineRef } from "./links";
import { role, type Def, type DefId, type Role, type Use } from "./locals";
import { useReview } from "./review-page";
import { treeRows, type TreeRow } from "./tree";
import { DiffStat } from "./ui";

/** One row of the diff as it is drawn: every row has a fixed height, so the
    virtualizer never measures. */
type Row =
  | { kind: "file"; parsed: ParsedFile; index: number; collapsed: boolean }
  | { kind: "hunk"; header: string; file: number; gap: GapIndex; expand: Expand[] }
  | { kind: "tail"; file: number; gap: GapIndex; expand: Expand[] }
  | { kind: "line"; line: Line; file: number; path: string }
  | { kind: "pair"; pair: Extract<SplitItem, { kind: "pair" }>; file: number; path: string }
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
      return 24;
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

function splitRow(item: SplitItem, file: number, path: string): Row {
  switch (item.kind) {
    case "hunk":
      return { ...item, file };
    case "tail":
      return { ...item, file };
    case "pair":
      return { kind: "pair", pair: item, file, path };
  }
}

function itemRow(item: Item, file: number, path: string): Row {
  switch (item.kind) {
    case "hunk":
      return { ...item, file };
    case "tail":
      return { ...item, file };
    case "line":
      return { kind: "line", line: item.line, file, path };
  }
}

/** What's known of a file beyond its diff: its new side's lines, once
    fetched, and which of its gaps are expanded. */
type Context = { lines?: readonly string[]; expansion: Expansion };

function textRows(p: ParsedFile, index: number, context: Context, mode: DiffMode): Row[] {
  const its = items(p.hunks, context.lines, context.expansion);
  const path = filePath(p.file);
  switch (mode) {
    case "unified":
      return its.map((item) => itemRow(item, index, path));
    case "split":
      return split(its).map((item) => splitRow(item, index, path));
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

/** The file, or the line of one, that the URL's fragment names. */
type Target = { file: number; line?: LineRef };

const sameTarget = (a: Target | undefined, b: Target | undefined) =>
  a?.file === b?.file && a?.line?.side.kind === b?.line?.side.kind && a?.line?.line === b?.line?.line;

function isTarget(row: Row, t: Target | undefined): boolean {
  switch (row.kind) {
    case "line":
      return isTargetLine(row.line, row.file, t);
    case "pair":
      return isTargetLine(row.pair.old, row.file, t) || isTargetLine(row.pair.new_, row.file, t);
    case "file":
    case "hunk":
    case "tail":
    case "note":
    case "end":
      return false;
  }
}

function isTargetLine(l: Line | undefined, file: number, t: Target | undefined): boolean {
  if (!l || !t?.line || file !== t.file) return false;
  return lineNo(l, t.line.side) === t.line.line;
}

/** Whether one half of a split row is the target: a line on that half's side. */
function isTargetHalf(l: Line | undefined, side: LineRef["side"], file: number, t: Target | undefined): boolean {
  return t?.line?.side.kind === side.kind && isTargetLine(l, file, t);
}

/** A line's number on one side of the diff; undefined when it isn't on that side. */
function lineNo(l: Line, side: LineRef["side"]): number | undefined {
  switch (l.type) {
    case "normal":
      return side.kind === "Old" ? l.old : l.new_;
    case "add":
      return side.kind === "New" ? l.new_ : undefined;
    case "del":
      return side.kind === "Old" ? l.old : undefined;
  }
}

export function Files() {
  const { shown } = useReview();
  const diff = () => shown().diff;
  const files = () => shown().files();
  return (
    <>
      <Show when={diff().error}>
        <p class="error">{String(diff().error)}</p>
      </Show>
      <Show when={files()}>{(fs) => <DiffView files={fs()} />}</Show>
    </>
  );
}

type TreeLeaf = { p: ParsedFile; index: number };

const indent = (depth: number) => ({ "padding-left": `${8 + depth * 16}px` });

function TreeDir(props: {
  row: Extract<TreeRow<TreeLeaf>, { kind: "dir" }>;
  collapsed: boolean;
  toggle: (path: string) => void;
}) {
  return (
    <button
      class={props.collapsed ? "tree-item tree-folder-row tree-closed" : "tree-item tree-folder-row"}
      style={indent(props.row.depth)}
      onClick={() => props.toggle(props.row.path)}
      title={props.row.path}
    >
      <ChevronIcon class="tree-chevron" />
      <FolderIcon class="tree-folder" />
      <span class="tree-name">{props.row.name}</span>
    </button>
  );
}

function TreeFile(props: { row: Extract<TreeRow<TreeLeaf>, { kind: "file" }>; active: boolean }) {
  const file = () => props.row.leaf.p.file;
  return (
    <a
      class={`tree-item ${props.active ? "tree-active" : ""}`}
      style={indent(props.row.depth)}
      href={anchor({ path: filePath(file()) })}
      bool:noscroll={true}
      title={filePath(file())}
    >
      <span class="tree-chevron-space" />
      <FileStatusIcon status={file().status} />
      <span class="tree-name">{props.row.name}</span>
    </a>
  );
}

export function DiffView(props: { files: ParsedFile[] }) {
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
  /** Shows the line a target names, if it's in a gap of its file. */
  const uncover = async (t: Target) => {
    if (!t.line) return;
    const p = props.files[t.file]!;
    const ls = await linesOf(p);
    if (!ls) return;
    const gs = gaps(p.hunks, ls);
    const at = gapAt(gs, t.line.side, t.line.line);
    if (!at) return;
    const e = expanded().get(p) ?? noExpansion;
    const next = expandTo(e, at.index, gs[at.index]!, at.offset);
    if (next !== e) setExpanded((m) => new Map(m).set(p, next));
  };
  const [colours, setColours] = createSignal<ReadonlyMap<number, FileColours>>(new Map());
  const asked = new Set<number>();
  const colour = (index: number) => {
    if (asked.has(index)) return;
    asked.add(index);
    const f = props.files[index]!.file;
    void Promise.all([f.old && syntax(f.old), f.new_ && syntax(f.new_)]).then(([old, new_]) => {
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
    if (hover()) leave();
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
  const location = useLocation();
  const target = createMemo(
    (): Target | undefined => {
      const paths = props.files.map((p) => filePath(p.file));
      const a = parseAnchor(location.hash, new Set(paths));
      return a && { file: paths.indexOf(a.path), line: a.line };
    },
    undefined,
    { equals: sameTarget },
  );
  const reveal = (t: Target) => {
    if (t.line && collapsed().has(t.file)) toggle(t.file);
    const { rows, fileRows, fileTops } = view();
    const first = fileRows[t.file]!;
    let row = first;
    let top = fileTops[t.file]!;
    for (let i = first; t.line && i < rows.length && rows[i]!.kind !== "end"; i++) {
      if (isTarget(rows[i]!, t)) {
        row = i;
        break;
      }
      top += rowHeight(rows[i]!);
    }
    if (row === first) return virtualizer.scrollToIndex(row, { align: "start" });
    const y = margin() + top;
    const inView = y >= window.scrollY && y + rowHeight(rows[row]!) <= window.scrollY + window.innerHeight;
    if (!inView) virtualizer.scrollToIndex(row, { align: "center" });
  };
  const show = (t: Target) => void uncover(t).then(() => requestAnimationFrame(() => reveal(t)));
  createEffect(
    on(target, (t) => {
      if (t) show(t);
    }),
  );
  const navigate = useNavigate();
  const [hover, setHover] = createSignal<SymbolRef>();
  const [card, setCard] = createSignal<Card>();
  let cardTimer: ReturnType<typeof setTimeout> | undefined;
  const sideSyntax = (s: SymbolRef): Syntax | undefined => onSide(colours().get(s.file), s.side);
  const definition = (s: SymbolRef): Def => {
    const d = sideSyntax(s)?.locals?.defs[s.def];
    if (!d) throw new Error(`definition ${s.def} isn't in file ${s.file}`);
    return d;
  };
  const leave = () => {
    clearTimeout(cardTimer);
    setHover(undefined);
    setCard(undefined);
  };
  const showCard = async (s: SymbolRef, rect: DOMRect) => {
    const d = definition(s);
    const f = props.files[s.file]!.file;
    const version = onSide({ old: f.old, new_: f.new_ }, s.side);
    if (!version) throw new Error(`${filePath(f)} has no ${s.side.kind} side`);
    const text = splitLines(await blobText(version.blob))[d.line];
    if (text === undefined) throw new Error(`${version.path} has no line ${d.line + 1}`);
    if (hover() === s) setCard({ symbol: s, rect, line: d.line + 1, text });
  };
  const enter = (s: SymbolRef, r: Role, el: HTMLElement) => {
    leave();
    setHover(s);
    switch (r) {
      case "definition":
        return;
      case "reference":
        cardTimer = setTimeout(() => void showCard(s, el.getBoundingClientRect()), hoverDelay);
    }
  };
  const goToDefinition = (s: SymbolRef) => {
    if (!window.getSelection()?.isCollapsed) return;
    const t: Target = { file: s.file, line: { side: s.side, line: definition(s).line + 1 } };
    const hash = anchor({ path: filePath(props.files[s.file]!.file), line: t.line });
    leave();
    if (location.hash === hash) return show(t);
    navigate(`${location.pathname}${location.search}${hash}`, { scroll: false });
  };
  const symbols: Symbols = {
    lit: (s) => sameSymbol(hover(), s),
    enter,
    leave,
    click: (s, r) => {
      switch (r) {
        case "definition":
          return;
        case "reference":
          return goToDefinition(s);
      }
    },
  };
  let filterInput!: HTMLInputElement;
  const position = () => window.scrollY - margin();
  const rowTops = createMemo(() => {
    let top = 0;
    return view().rows.map((r) => {
      const at = top;
      top += rowHeight(r);
      return at;
    });
  });
  const hunkRows = createMemo(() => view().rows.flatMap((r, i) => (r.kind === "hunk" ? [i] : [])));
  const scrollToRow = (row: number | undefined) => {
    if (row !== undefined) virtualizer.scrollToIndex(row, { align: "start" });
  };
  const toggleCurrent = () => {
    toggle(active());
    scrollToRow(view().fileRows[active()]);
  };
  useActions({
    Next_file: () => scrollToRow(after(view().fileRows, rowTops(), position())),
    Previous_file: () => scrollToRow(before(view().fileRows, rowTops(), position())),
    Next_hunk: () => scrollToRow(after(hunkRows(), rowTops(), position())),
    Previous_hunk: () => scrollToRow(before(hunkRows(), rowTops(), position())),
    Toggle_file: toggleCurrent,
    Filter_files: () => filterInput.focus(),
  });
  const shown = () =>
    props.files
      .map((p, index) => ({ p, index }))
      .filter(({ p }) => filePath(p.file).toLowerCase().includes(filter().toLowerCase()));
  const [closedDirs, setClosedDirs] = createSignal<ReadonlySet<string>>(new Set());
  const toggleDir = (path: string) =>
    setClosedDirs((s) => {
      const next = new Set(s);
      if (!next.delete(path)) next.add(path);
      return next;
    });
  const tree = createMemo(() =>
    treeRows(
      shown().map((leaf) => ({ path: filePath(leaf.p.file), leaf })),
      closedDirs(),
    ),
  );
  return (
    <SymbolsContext.Provider value={symbols}>
    <div class="files">
      <Show when={card()}>{(c) => <HoverCard card={c()} syntax={sideSyntax(c().symbol)} />}</Show>
      <nav class="file-tree">
        <input
          ref={filterInput}
          class="filter"
          placeholder="Filter files…"
          value={filter()}
          onInput={(e) => setFilter(e.currentTarget.value)}
        />
        <div class="tree-items">
          <For each={tree()}>
            {(row) => (
              <Switch>
                <Match when={row.kind === "dir" && row}>
                  {(d) => <TreeDir row={d()} collapsed={closedDirs().has(d().path)} toggle={toggleDir} />}
                </Match>
                <Match when={row.kind === "file" && row}>
                  {(f) => <TreeFile row={f()} active={active() === f().leaf.index} />}
                </Match>
              </Switch>
            )}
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
                    {(row) => (
                      <RowView row={row} toggle={toggle} expand={expandGap} colours={colours()} target={target()} />
                    )}
                  </Show>
                </div>
              )}
            </For>
          </div>
        </div>
      </div>
    </div>
    </SymbolsContext.Provider>
  );
}

/** How long the pointer rests on a name before its definition is shown, in ms. */
const hoverDelay = 300;

/** A name in the diff by what it refers to: a definition of one side of a file. */
type SymbolRef = { file: number; side: A.Side; def: DefId };

const sameSymbol = (a: SymbolRef | undefined, b: SymbolRef) =>
  a !== undefined && a.file === b.file && a.side.kind === b.side.kind && a.def === b.def;

/** What the names in the diff do: whether one is lit, as every use of the
    name under the pointer is, and what entering, leaving and clicking one does. */
type Symbols = {
  lit: (s: SymbolRef) => boolean;
  enter: (s: SymbolRef, r: Role, el: HTMLElement) => void;
  leave: () => void;
  click: (s: SymbolRef, r: Role) => void;
};

const SymbolsContext = createContext<Symbols>();

/** The line a name is defined on, shown by the name at rect. */
type Card = { symbol: SymbolRef; rect: DOMRect; line: number; text: string };

function onSide<T>(sides: { old?: T; new_?: T } | undefined, side: A.Side): T | undefined {
  switch (side.kind) {
    case "Old":
      return sides?.old;
    case "New":
      return sides?.new_;
  }
}

/** Below the name, or above it when there's no room below. */
function HoverCard(props: { card: Card; syntax: Syntax | undefined }) {
  const height = 56;
  const top = () => {
    const r = props.card.rect;
    return r.bottom + 4 + height > window.innerHeight ? r.top - 4 - height : r.bottom + 4;
  };
  const indent = () => /^ */.exec(props.card.text)![0].length;
  return (
    <div class="hover-card" style={{ left: `${props.card.rect.left}px`, top: `${top()}px`, height: `${height}px` }}>
      <div class="hover-card-where">Defined on line {props.card.line}</div>
      <code class="hover-card-code">
        <span style={{ "margin-left": `-${indent()}ch` }}>
          <Text text={props.card.text} syntax={props.syntax} line={props.card.line} />
        </span>
      </code>
    </div>
  );
}

/** The first of the rows that starts below a position, by the rows' offsets. */
function after(rows: number[], tops: number[], at: number): number | undefined {
  return rows.find((r) => tops[r]! > at + 1);
}

/** The last of the rows that starts above a position, by the rows' offsets. */
function before(rows: number[], tops: number[], at: number): number | undefined {
  return rows.filter((r) => tops[r]! < at - 1).pop();
}

/** The syntax of a file's two sides, where its language has a grammar. */
type FileColours = { old?: Syntax; new_?: Syntax };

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
  target: Target | undefined;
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
        {(r) => (
          <LineView
            line={r().line}
            file={r().file}
            path={r().path}
            colours={props.colours.get(r().file)}
            target={isTarget(r(), props.target)}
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
            target={{
              old: isTargetHalf(r().pair.old, oldSide, r().file, props.target),
              new_: isTargetHalf(r().pair.new_, newSide, r().file, props.target),
            }}
          />
        )}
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
        <a href={anchor({ path: filePath(f()) })} bool:noscroll={true}>
          {filePath(f())}
        </a>
      </code>
      <span class="file-header-end">
        <DiffStat additions={props.parsed.additions} deletions={props.parsed.deletions} />
      </span>
    </div>
  );
}

type Piece = { text: string; class?: string; changed: boolean; use?: Use };

/** Cuts a line where its syntax runs, its changed words or its resolved names
    begin or end. */
function pieces(
  text: string,
  runs: Run[] | undefined,
  names: string[],
  segments: Segment[] | undefined,
  uses: Use[] | undefined,
): Piece[] {
  const cuts = new Set<number>([0, text.length]);
  for (const [s, e] of [...(runs ?? []), ...(uses ?? [])]) cuts.add(Math.min(s, text.length)).add(Math.min(e, text.length));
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
      use: uses?.find(([us, ue]) => us <= s && e <= ue),
    });
  }
  return out;
}

/** Where a line's text is in the diff: the names of a line that says so can
    be hovered and followed. */
type TextAt = { file: number; side: A.Side };

/** A resolved name in a line. */
function SymbolView(props: { text: string; class?: string; symbol: SymbolRef; role: Role }) {
  const symbols = useContext(SymbolsContext);
  if (!symbols) throw new Error("a name outside a diff");
  return (
    <span
      class={`sym sym-${props.role} ${props.class ?? ""}${symbols.lit(props.symbol) ? " sym-lit" : ""}`}
      onMouseEnter={(e) => symbols.enter(props.symbol, props.role, e.currentTarget)}
      onMouseLeave={() => symbols.leave()}
      onClick={() => symbols.click(props.symbol, props.role)}
    >
      {props.text}
    </span>
  );
}

function Text(props: { text: string; segments?: Segment[]; syntax?: Syntax; line?: number; at?: TextAt }) {
  const index = () => (props.line === undefined ? undefined : props.line - 1);
  const runs = () => (index() === undefined ? undefined : props.syntax?.highlights.lines[index()!]);
  const locals = () => (props.at ? props.syntax?.locals : undefined);
  const uses = () => (index() === undefined ? undefined : locals()?.lines[index()!]);
  const symbol = (p: Piece) => {
    const at = props.at;
    const l = locals();
    if (!p.use || !at || !l) return undefined;
    return { ref: { ...at, def: p.use[2] }, role: role(l, index()!, p.use) };
  };
  return (
    <span class="text">
      <Show when={runs() || props.segments || uses()?.length} fallback={props.text}>
        <For each={pieces(props.text, runs(), props.syntax?.highlights.names ?? [], props.segments, uses())}>
          {(p) => {
            const s = symbol(p);
            const inner = s ? (
              <SymbolView text={p.text} class={p.class} symbol={s.ref} role={s.role} />
            ) : p.class ? (
              <span class={p.class}>{p.text}</span>
            ) : (
              p.text
            );
            return p.changed ? <mark>{inner}</mark> : inner;
          }}
        </For>
      </Show>
    </span>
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

const oldSide: LineRef["side"] = { kind: "Old" };
const newSide: LineRef["side"] = { kind: "New" };

function LineView(props: { line: Line; file: number; path: string; colours?: FileColours; target: boolean }) {
  const l = props.line;
  const cls = (c: string) => (props.target ? `${c} line-target` : c);
  switch (l.type) {
    case "normal":
      return (
        <div class={cls("line")}>
          <LineNo path={props.path} side={oldSide} line={l.old} />
          <LineNo path={props.path} side={newSide} line={l.new_} />
          <span class="marker" />
          <Text text={l.text} syntax={props.colours?.new_} line={l.new_} at={{ file: props.file, side: newSide }} />
        </div>
      );
    case "add":
      return (
        <div class={cls("line added")}>
          <span class="no" />
          <LineNo path={props.path} side={newSide} line={l.new_} />
          <span class="marker">+</span>
          <Text text={l.text} segments={l.segments} syntax={props.colours?.new_} line={l.new_} at={{ file: props.file, side: newSide }} />
        </div>
      );
    case "del":
      return (
        <div class={cls("line deleted")}>
          <LineNo path={props.path} side={oldSide} line={l.old} />
          <span class="no" />
          <span class="marker">−</span>
          <Text text={l.text} segments={l.segments} syntax={props.colours?.old} line={l.old} at={{ file: props.file, side: oldSide }} />
        </div>
      );
  }
}

type HalfProps = { side: "old" | "new"; file: number; path: string; colours?: FileColours; target: boolean };

function Half(props: HalfProps & { line?: Line }) {
  return (
    <Show when={props.line} fallback={<span class="half half-empty" />}>
      {(l) => <HalfLine {...props} line={l()} />}
    </Show>
  );
}

function HalfLine(props: HalfProps & { line: Line }) {
  const l = props.line;
  const cls = (c: string) => (props.target ? `${c} line-target` : c);
  switch (l.type) {
    case "normal": {
      const [no, side] = props.side === "old" ? [l.old, oldSide] : [l.new_, newSide];
      return (
        <span class={cls("half")}>
          <LineNo path={props.path} side={side} line={no} />
          <span class="marker" />
          <Text text={l.text} syntax={onSide(props.colours, side)} line={no} at={{ file: props.file, side }} />
        </span>
      );
    }
    case "add":
      return (
        <span class={cls("half added")}>
          <LineNo path={props.path} side={newSide} line={l.new_} />
          <span class="marker">+</span>
          <Text text={l.text} segments={l.segments} syntax={props.colours?.new_} line={l.new_} at={{ file: props.file, side: newSide }} />
        </span>
      );
    case "del":
      return (
        <span class={cls("half deleted")}>
          <LineNo path={props.path} side={oldSide} line={l.old} />
          <span class="marker">−</span>
          <Text text={l.text} segments={l.segments} syntax={props.colours?.old} line={l.old} at={{ file: props.file, side: oldSide }} />
        </span>
      );
  }
}

function PairView(props: {
  pair: Extract<SplitItem, { kind: "pair" }>;
  file: number;
  path: string;
  colours?: FileColours;
  target: { old: boolean; new_: boolean };
}) {
  return (
    <div class="line split-line">
      <Half
        line={props.pair.old}
        side="old"
        file={props.file}
        path={props.path}
        colours={props.colours}
        target={props.target.old}
      />
      <Half
        line={props.pair.new_}
        side="new"
        file={props.file}
        path={props.path}
        colours={props.colours}
        target={props.target.new_}
      />
    </div>
  );
}
