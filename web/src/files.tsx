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
  type ParentProps,
} from "solid-js";
import { createWindowVirtualizer, type Virtualizer } from "@tanstack/solid-virtual";
import { A as Link, useLocation, useNavigate, useSearchParams } from "@solidjs/router";
import type * as A from "./api";
import { blobText } from "./blobs";
import {
  expand,
  filePath,
  gaps,
  endingAt,
  items,
  lineNo,
  pathOn,
  split,
  splitLines,
  stepTo,
  statusLabel,
  type Expand,
  type Expansion,
  type GapIndex,
  type Item,
  type Line,
  type ParsedFile,
  type Segment,
  type SplitItem,
  type Step,
} from "./diffs";
import { highlights, type Highlights } from "./highlight";
import { createFlash } from "./flash";
import { readNames } from "./file-names";
import { followIndex, isIndexed } from "./index-follower";
import { IndexMark } from "./index-mark";
import {
  ChevronIcon,
  ExpandAllIcon,
  ExpandDownIcon,
  ExpandUpIcon,
  FileStatusIcon,
  FolderIcon,
  PlusIcon,
} from "./icons";
import { useActions } from "./keymap";
import { anchor, diffRange, parseAnchor, rangeParam, type LineName, type LineRef, type Range } from "./links";
import type { CodePage } from "./look-up";
import { withAfter, type Spot } from "./names";
import { createPeek, peekHeight, type Peek, type SavedPeek } from "./peek";
import { PeekView } from "./peek-view";
import { pointing } from "./pointing";
import { useScrollMemory } from "./scroll-memory";
import { Text } from "./text";
import { useReview, type Rebased, type Viewing } from "./review-page";
import { fromBase } from "./revisions";
import { shortOid } from "./format";
import {
  Composer,
  currentLines,
  InlineThread,
  linesLabel,
  pendingThreads,
  PendingThreadView,
  type Drafting,
  type Write,
  type PendingThread,
} from "./threads";
import { treeRows, type TreeRow } from "./tree";
import { DiffStat, Message } from "./ui";
import { columns, wrappedRows } from "./wrap";

/** One row of the diff as it is drawn. Threads, drafted threads and the
    comment box are measured once drawn, and so are lines, which wrap;
    every other row has a fixed height. */
type Row =
  | { kind: "file"; parsed: ParsedFile; index: number; collapsed: boolean }
  | { kind: "hunk"; header: string; file: number; gap: GapIndex; expand: Expand[] }
  | { kind: "tail"; file: number; gap: GapIndex; expand: Expand[] }
  | { kind: "line"; line: Line; file: number; path: string }
  | { kind: "pair"; pair: Extract<SplitItem, { kind: "pair" }>; file: number; path: string }
  | { kind: "thread"; thread: A.Thread; file: number }
  | { kind: "pending"; pending: PendingThread; file: number }
  | { kind: "composer"; span: Span; file: number }
  | { kind: "peek"; file: number }
  | { kind: "note"; text: string }
  | { kind: "end"; collapsed: boolean };

const lineHeight = 24;

/** A row's height, or an estimate until it is measured. */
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
      return lineHeight;
    case "thread":
      return 56 + 72 * row.thread.comments.length;
    case "pending":
      return 110;
    case "composer":
      return 170;
    case "peek":
      return peekHeight;
    case "note":
      return 40;
    case "end":
      return 16;
  }
}

const lineColumns = new WeakMap<Line, number>();

/** The columns a line's text takes, worked out once per line. */
function columnsOf(l: Line): number {
  let n = lineColumns.get(l);
  if (n === undefined) {
    n = columns(l.text);
    lineColumns.set(l, n);
  }
  return n;
}

/** The columns of a row's longest line; 0 for a row that isn't lines. */
function rowColumns(row: Row): number {
  switch (row.kind) {
    case "line":
      return columnsOf(row.line);
    case "pair":
      return Math.max(row.pair.old ? columnsOf(row.pair.old) : 0, row.pair.new_ ? columnsOf(row.pair.new_) : 0);
    case "file":
    case "hunk":
    case "tail":
    case "thread":
    case "pending":
    case "composer":
    case "peek":
    case "note":
    case "end":
      return 0;
  }
}

/** A row's estimated height when lines wrap at `width` columns. */
function wrappedHeight(row: Row, width: number): number {
  switch (row.kind) {
    case "line":
    case "pair":
      return lineHeight * wrappedRows(rowColumns(row), width);
    case "file":
    case "hunk":
    case "tail":
    case "thread":
    case "pending":
    case "composer":
    case "peek":
    case "note":
    case "end":
      return rowHeight(row);
  }
}

/** What the diff's lines measure on screen, read from hidden lines drawn as
    theirs are: the width a line's text has in each mode, and a character's width. */
type Geometry = { text: Record<DiffMode, number>; ch: number };

const sameGeometry = (a: Geometry | undefined, b: Geometry | undefined) =>
  a?.text.unified === b?.text.unified && a?.text.split === b?.text.split && a?.ch === b?.ch;

/** The characters the probe line holds to measure one character's width. */
const probeLength = 64;

/** The file a row belongs to, by index, if it is one file's. */
function rowFile(row: Row): number | undefined {
  switch (row.kind) {
    case "file":
      return row.index;
    case "hunk":
    case "tail":
    case "line":
    case "pair":
    case "thread":
    case "pending":
    case "composer":
    case "peek":
      return row.file;
    case "note":
    case "end":
      return undefined;
  }
}

/** How the diff is drawn: one column of lines, or the old side beside the new. */
export type DiffMode = "unified" | "split";

/** Whether the files that came from a moved base alone are drawn. */
type BaseFiles = "hidden" | "shown";

/** What a link asks for with ?base=; hidden when it doesn't say. */
function baseFiles(param: string | string[] | undefined): BaseFiles {
  switch (param) {
    case "shown":
      return "shown";
    case undefined:
    case "hidden":
      return "hidden";
    default:
      console.warn("unknown base files in the URL", param);
      return "hidden";
  }
}

/** The current page's URL with one query parameter set, or removed when undefined. */
function withParam(location: { pathname: string; search: string }, name: string, value: string | undefined): string {
  const q = new URLSearchParams(location.search);
  if (value === undefined) q.delete(name);
  else q.set(name, value);
  const s = q.toString();
  return s ? `${location.pathname}?${s}` : location.pathname;
}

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

/** Lines picked on one side of a file, first to last. */
type Span = { file: number; side: A.Side; first: number; last: number };

/** Lines being picked by dragging from a line's comment button: where the
    drag started and the line it is over now. */
type Picking = { file: number; side: A.Side; from: number; to: number };

const spanOf = (p: Picking): Span => ({
  file: p.file,
  side: p.side,
  first: Math.min(p.from, p.to),
  last: Math.max(p.from, p.to),
});

/** How lines of the diff start threads, where they can. */
type Commenting = {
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
const CommentingContext = createContext<() => Commenting | undefined>(() => undefined);

/** Ticking files viewed, by their place in the diff; absent where the diff doesn't offer it. */
type FileViewing = { viewed: (file: number) => boolean; set: (file: number, viewed: boolean) => void };

const ViewingContext = createContext<() => FileViewing | undefined>(() => undefined);

/** What the names of a diff's lines need: the commit, path and line that a line
    on one side of a file is, its name on the page, and the peek to show them in. */
type Names = {
  spotOf: (file: number, side: A.Side, line: number) => Spot;
  nameOf: (file: number, side: A.Side, line: number) => LineName;
  peek: Peek;
};

const NamesContext = createContext<Names>();

function useNames(): Names {
  const names = useContext(NamesContext);
  if (!names) throw new Error("a line of a diff drawn outside one");
  return names;
}

function fileSpot(file: A.FileDiff, range: Range, side: A.Side, line: number): Spot {
  switch (side.kind) {
    case "Old":
      return { commit: range.from, path: file.old!.path, line };
    case "New":
      return { commit: range.to, path: file.new_!.path, line };
  }
}

/** Whether a line, or the half of it on one side, is among the lines picked. */
function isPicked(span: Span | undefined, file: number, l: Line, side?: A.Side): boolean {
  if (!span || span.file !== file || (side && side.kind !== span.side.kind)) return false;
  const n = lineNo(l, span.side);
  return n !== undefined && span.first <= n && n <= span.last;
}

/** A row drawn under the line its lines end on: a thread, a drafted thread or
    the comment box. */
type Note = { side: A.Side; line_end: number; row: Row };

const rowsOf = (notes: readonly Note[]) => notes.map((n) => n.row);

/** The side's notes among those ending at a line. */
const onSide = (notes: readonly Note[], side: A.Side["kind"]) => notes.filter((n) => n.side.kind === side);

/** Rows with each note drawn after the line it ends on. */
function withNotes(rows: Row[], notes: readonly Note[]): Row[] {
  if (notes.length === 0) return rows;
  return rows.flatMap((r) => [r, ...notesAfter(r, notes)]);
}

function notesAfter(r: Row, notes: readonly Note[]): Row[] {
  switch (r.kind) {
    case "line":
      return rowsOf(endingAt(r.line, notes));
    case "pair":
      return rowsOf([
        ...(r.pair.old ? endingAt(r.pair.old, onSide(notes, "Old")) : []),
        ...(r.pair.new_ ? endingAt(r.pair.new_, onSide(notes, "New")) : []),
      ]);
    case "file":
    case "hunk":
    case "tail":
    case "thread":
    case "pending":
    case "composer":
    case "peek":
    case "note":
    case "end":
      return [];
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
    fetched, which of its gaps are expanded, and what is drawn under its lines. */
type Context = { lines?: readonly string[]; expansion: Expansion; notes: readonly Note[] };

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
      return withNotes(textRows(p, index, context, mode), context.notes);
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

type Layout = { rows: Row[]; fileRows: number[] };

/** The rows of the diff, with collapsed files drawn as their header alone;
    and which row each file's header is. */
function layout(
  files: ParsedFile[],
  collapsed: ReadonlySet<number>,
  content: (p: ParsedFile, index: number) => Row[],
): Layout {
  const rows: Row[] = [];
  const fileRows: number[] = [];
  files.forEach((parsed, index) => {
    const isCollapsed = collapsed.has(index);
    fileRows.push(rows.length);
    rows.push({ kind: "file", parsed, index, collapsed: isCollapsed });
    if (!isCollapsed) rows.push(...content(parsed, index));
    rows.push({ kind: "end", collapsed: isCollapsed });
  });
  return { rows, fileRows };
}

/** The file, or the line of one, that the URL's fragment names. */
type Target = { file: number; line?: LineRef };

const sameTarget = (a: Target | undefined, b: Target | undefined) =>
  a?.file === b?.file && a?.line?.side.kind === b?.line?.side.kind && a?.line?.line === b?.line?.line;

/** The lines a row draws. */
function rowLines(row: Row): Line[] {
  switch (row.kind) {
    case "line":
      return [row.line];
    case "pair":
      return [row.pair.old, row.pair.new_].filter((l) => l !== undefined);
    case "file":
    case "hunk":
    case "tail":
    case "thread":
    case "pending":
    case "composer":
    case "peek":
    case "note":
    case "end":
      return [];
  }
}

const isTarget = (row: Row, t: Target | undefined): boolean =>
  rowLines(row).some((l) => isTargetLine(l, rowFile(row), t));

function isTargetLine(l: Line | undefined, file: number | undefined, t: Target | undefined): boolean {
  if (!l || !t?.line || file !== t.file) return false;
  return lineNo(l, t.line.side) === t.line.line;
}

/** Whether one half of a split row is the target: a line on that half's side. */
function isTargetHalf(l: Line | undefined, side: LineRef["side"], file: number, t: Target | undefined): boolean {
  return t?.line?.side.kind === side.kind && isTargetLine(l, file, t);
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

export function Files() {
  const { review, shown, shownLatest, rebased, drafting, viewing } = useReview();
  const [search] = useSearchParams();
  const diff = () => shown().diff;
  /** The files to draw, the commits they are compared between, and how many
      from a moved base are left out; absent until read. */
  const drawn = createMemo((): { files: ParsedFile[]; range: Range; hidden: number } | undefined => {
    const fs = shown().files();
    const d = diff().latest;
    if (!fs || !d) return undefined;
    const range = diffRange(d);
    const r = rebased();
    if (!r) return { files: fs, range, hidden: 0 };
    const t = r.touched();
    if (!t) return undefined;
    const authored = fs.filter((p) => !fromBase(p.file, t));
    const files = baseFiles(search.base) === "shown" ? fs : authored;
    return { files, range, hidden: fs.length - authored.length };
  });
  /** Threads are drawn on the latest revision's diff, where their lines are. */
  const threads = () => (shownLatest() ? review().threads.filter((t) => currentLines(t) !== undefined) : []);
  return (
    <>
      <Show when={diff().error}>
        <p class="error">
          <Message text={String(diff().error)} />
        </p>
      </Show>
      <Show when={rebased()}>{(r) => <BaseNotice rebased={r()} fromBase={drawn()?.hidden} />}</Show>
      <Show when={drawn()}>{(d) => (
          <DiffView
            files={d().files}
            range={d().range}
            threads={threads()}
            drafting={shownLatest() ? drafting() : undefined}
            viewing={shownLatest() ? viewing() : undefined}
          />
        )}</Show>
    </>
  );
}

/** Above a comparison of two revisions whose bases differ: says the base
    moved, and hides or shows the files that came from it alone. */
function BaseNotice(props: { rebased: Rebased; fromBase: number | undefined }) {
  const location = useLocation();
  const [search] = useSearchParams();
  const shown = () => baseFiles(search.base) === "shown";
  const files = (n: number) => (n === 1 ? "1 file" : `${n} files`);
  return (
    <div class="base-notice">
      <span>
        The base moved between revision {props.rebased.from.n} and revision {props.rebased.to.n}, from{" "}
        <code class="oid">{shortOid(props.rebased.from.base)}</code> to{" "}
        <code class="oid">{shortOid(props.rebased.to.base)}</code>, as a rebase does.{" "}
        <Show when={props.fromBase}>
          {(n) => (
            <>
              {files(n())} changed only in the base {n() === 1 ? "is" : "are"} {shown() ? "shown" : "hidden"}.
            </>
          )}
        </Show>
      </span>
      <Show when={props.fromBase}>
        <Link href={withParam(location, "base", shown() ? undefined : "shown")}>
          {shown() ? "Hide them" : "Show them"}
        </Link>
      </Show>
    </div>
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

/** What of a diff is folded and unfolded, by path, and the peek open in it. */
type Folds = { collapsed: string[]; expanded: { path: string; gaps: Expansion }[]; peek?: SavedPeek };

/** The numbers of the lines that rows draw on each side. */
function linesDrawn(rows: readonly Row[]): Record<A.Side["kind"], ReadonlySet<number>> {
  const lines = rows.flatMap(rowLines);
  const on = (side: LineRef["side"]) => new Set(lines.flatMap((l) => lineNo(l, side) ?? []));
  return { Old: on(oldSide), New: on(newSide) };
}

export function DiffView(props: {
  files: ParsedFile[];
  /** The commits the files are compared between. */
  range: Range;
  threads: readonly A.Thread[];
  drafting?: Drafting;
  viewing?: Viewing;
}) {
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
  const [picking, setPicking] = createSignal<Picking>();
  const [composing, setComposing] = createSignal<Span>();
  const [composerText, setComposerText] = createSignal("");
  const finishPicking = () => {
    const p = picking();
    if (!p) return;
    setPicking(undefined);
    setComposing(spanOf(p));
  };
  onMount(() => {
    window.addEventListener("mouseup", finishPicking);
    onCleanup(() => window.removeEventListener("mouseup", finishPicking));
  });
  const commenting = createMemo((): Commenting | undefined => {
    const drafting = props.drafting;
    return (
      drafting && {
        begin: (file, side, line) => setPicking({ file, side, from: line, to: line }),
        over: (file, l, side) => {
          const p = picking();
          if (!p || p.file !== file || (side && side.kind !== p.side.kind)) return;
          const n = lineNo(l, p.side);
          if (n !== undefined && n !== p.to) setPicking({ ...p, to: n });
        },
        picked: () => {
          const p = picking();
          return p ? spanOf(p) : composing();
        },
        text: composerText,
        setText: setComposerText,
        cancel: () => {
          setComposing(undefined);
          setComposerText("");
        },
        submit: async (span, write) => {
          const path = pathOn(props.files[span.file]!.file, span.side);
          if (path === undefined) throw new Error("the file has no lines on that side");
          await write({
            kind: "Start_thread",
            value: { path, side: span.side, line_start: span.first, line_end: span.last, body: composerText() },
          });
          setComposing(undefined);
          setComposerText("");
        },
        drafting,
      }
    );
  });
  const drafted = createMemo(() => (props.drafting ? pendingThreads(props.drafting) : []));
  const composerRows = createMemo(() => {
    const c = composing();
    return c && { kind: "composer" as const, span: c, file: c.file };
  });
  /** What each file draws under its lines, kept while the things drawn are
      the same, so the file's rows aren't rebuilt. */
  const noted = new WeakMap<ParsedFile, { from: readonly unknown[]; notes: Note[] }>();
  const notesOn = (p: ParsedFile, index: number): Note[] => {
    const on = (path: string, side: A.Side) => path === pathOn(p.file, side);
    const threads = props.threads.filter((t) => {
      const at = currentLines(t);
      return at !== undefined && on(at.path, t.side);
    });
    const pending = drafted().filter((d) => {
      const at = currentLines(d.start);
      return at !== undefined && on(at.path, d.start.side);
    });
    const c = composerRows();
    const composer = c && c.file === index ? [c] : [];
    const from = [...threads, ...pending, ...composer];
    const had = noted.get(p);
    if (had && had.from.length === from.length && had.from.every((x, i) => x === from[i])) return had.notes;
    const notes: Note[] = [
      ...threads.flatMap((thread): Note[] => {
        const at = currentLines(thread);
        return at ? [{ side: thread.side, line_end: at.line_end, row: { kind: "thread", thread, file: index } }] : [];
      }),
      ...pending.flatMap((d): Note[] => {
        const at = currentLines(d.start);
        return at
          ? [{ side: d.start.side, line_end: at.line_end, row: { kind: "pending", pending: d, file: index } }]
          : [];
      }),
      ...composer.map((row): Note => ({ side: row.span.side, line_end: row.span.last, row })),
    ];
    noted.set(p, { from, notes });
    return notes;
  };
  const content = (p: ParsedFile, index: number): Row[] => {
    const blob = contextBlob(p);
    const context: Context = {
      lines: blob === undefined ? undefined : lines().get(blob),
      expansion: expanded().get(p) ?? noExpansion,
      notes: notesOn(p, index),
    };
    const b = built.get(p);
    if (
      b &&
      b.mode === mode() &&
      b.context.lines === context.lines &&
      b.context.expansion === context.expansion &&
      b.context.notes === context.notes
    )
      return b.rows;
    const rows = contentRows(p, index, context, mode());
    built.set(p, { context, mode: mode(), rows });
    return rows;
  };
  const targetOf = (name: LineName): Target | undefined => {
    const paths = props.files.map((p) => filePath(p.file));
    const a = parseAnchor(name, new Set(paths));
    return a && { file: paths.indexOf(a.path), line: a.line };
  };
  const rowOf = (name: LineName): Row | undefined => {
    const at = targetOf(name);
    return at && content(props.files[at.file]!, at.file).find((r) => isTarget(r, at));
  };
  const peek = createPeek<Row>({
    page: () => page,
    rows: () => view().rows,
    rowOf,
    below: () => {
      const { rows } = view();
      return rows[rows.findIndex((r) => r.kind === "peek") + 1];
    },
    element: (index) => list.querySelector<HTMLElement>(`.row[data-index="${index}"]`) ?? undefined,
  });
  /** The line the peek is under, and its row, kept while the peek stays there. */
  const peeked = createMemo(
    () => {
      const name = peek.line();
      return name === undefined ? undefined : targetOf(name);
    },
    undefined,
    { equals: sameTarget },
  );
  const peekRow = createMemo((): Row | undefined => {
    const at = peeked();
    return at && { kind: "peek", file: at.file };
  });
  /** A file's rows and the peek. It isn't one of the notes, as they redraw the file's lines. */
  const withPeek = (p: ParsedFile, index: number): Row[] => {
    const rows = content(p, index);
    const at = peeked();
    const row = peekRow();
    if (!at || !row || at.file !== index) return rows;
    const under = rows.findIndex((r) => isTarget(r, at));
    return under < 0 ? rows : withAfter(rows, under, row);
  };
  const view = createMemo(() => layout(props.files, collapsed(), withPeek));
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
  const oldIndex = followIndex(() => props.range.from, "follow");
  const newIndex = followIndex(() => props.range.to, "view");
  /** Said once the new side is indexed, as the names on deleted lines then differ from the others. */
  const oldNote = () =>
    isIndexed(newIndex(), props.range.to) && oldIndex() && !isIndexed(oldIndex(), props.range.from)
      ? "Not on deleted lines, as the commit they are from isn't indexed."
      : undefined;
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
  let probe!: HTMLDivElement;
  let probeChars!: HTMLSpanElement;
  const probeText: Partial<Record<DiffMode, HTMLSpanElement>> = {};
  const [margin, setMargin] = createSignal(0);
  const [geometry, setGeometry] = createSignal<Geometry | undefined>(undefined, { equals: sameGeometry });
  const readGeometry = (): Geometry => {
    const inner = (mode: DiffMode) => {
      const el = probeText[mode]!;
      const style = getComputedStyle(el);
      return el.clientWidth - parseFloat(style.paddingLeft) - parseFloat(style.paddingRight);
    };
    return {
      text: { unified: inner("unified"), split: inner("split") },
      ch: probeChars.getBoundingClientRect().width / probeLength,
    };
  };
  /** The columns a line has before it wraps, once the probe is measured. */
  const wrapWidth = createMemo(() => {
    const g = geometry();
    return g && Math.max(1, Math.floor(g.text[mode()] / g.ch));
  });
  const estimate = (row: Row): number => {
    const width = wrapWidth();
    return width === undefined ? rowHeight(row) : wrappedHeight(row, width);
  };
  const virtualizer = createWindowVirtualizer({
    get count() {
      return view().rows.length;
    },
    estimateSize: (i) => estimate(view().rows[i]!),
    /** A new function for each layout, so the virtualizer lays the rows out
        again but keeps the threads' measured heights. */
    get getItemKey() {
      const rows = view().rows;
      return (i: number) => rowKey(rows[i]!, i);
    },
    get scrollMargin() {
      return margin();
    },
    overscan: 30,
  });
  /** Where a row starts, below the top of the diff, as laid out so far. */
  const rowTop = (row: number) => virtualizer.measurementsCache[row]!.start - margin();
  const track = () => {
    const at = window.scrollY - margin() + 120;
    const tops = view().fileRows.map(rowTop);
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
    setGeometry(readGeometry());
    const resized = new ResizeObserver(() => setGeometry(readGeometry()));
    resized.observe(probe);
    onCleanup(() => resized.disconnect());
  });
  /** The first row wholly on screen, if the diff is scrolled into, as of the
      last scroll: by the time lines wrap at a new width, the rows are laid out anew. */
  let topRow: number | undefined;
  const keepTopRow = () => {
    topRow =
      window.scrollY <= margin()
        ? undefined
        : virtualizer.getVirtualItems().find((item) => item.start >= window.scrollY)?.index;
  };
  onMount(() => {
    window.addEventListener("scroll", keepTopRow, { passive: true });
    onCleanup(() => window.removeEventListener("scroll", keepTopRow));
  });
  /** When lines wrap at a new width, every height measured is wrong: forget
      them, measure the rows drawn again, and keep the row at the top in place. */
  createEffect(
    on(wrapWidth, (_, before) => {
      const top = before === undefined ? undefined : topRow;
      virtualizer.measure();
      for (const el of list.querySelectorAll<HTMLElement>(".row-measured")) virtualizer.measureElement(el);
      if (top !== undefined) virtualizer.scrollToIndex(top, { align: "start" });
    }),
  );
  createEffect(() => {
    for (const item of virtualizer.getVirtualItems()) {
      const row = view().rows[item.index];
      const index = row && rowFile(row);
      if (index === undefined) continue;
      colour(index);
      void linesOf(props.files[index]!);
      const { old, new_ } = props.files[index]!.file;
      if (old && isIndexed(oldIndex(), props.range.from)) void readNames(props.range.from, old.path);
      if (new_ && isIndexed(newIndex(), props.range.to)) void readNames(props.range.to, new_.path);
    }
  });
  const toggle = (index: number) =>
    setCollapsed((c) => {
      const next = new Set(c);
      if (!next.delete(index)) next.add(index);
      return next;
    });
  const setCollapsedOne = (index: number, shut: boolean) =>
    setCollapsed((c) => {
      const next = new Set(c);
      if (shut) next.add(index);
      else next.delete(index);
      return next;
    });
  /** Files ticked or unticked whose request hasn't finished, by path: they show as asked until it does. */
  const [ticking, setTicking] = createSignal<ReadonlyMap<string, boolean>>(new Map());
  const settle = (path: string) =>
    setTicking((t) => {
      const next = new Map(t);
      next.delete(path);
      return next;
    });
  const fileViewing = createMemo((): FileViewing | undefined => {
    const v = props.viewing;
    const file = (index: number) => props.files[index]!.file;
    const path = (index: number) => filePath(file(index));
    return (
      v && {
        viewed: (index) => ticking().get(path(index)) ?? v.viewed(file(index)),
        set: (index, viewed) => {
          const p = path(index);
          setTicking((t) => new Map(t).set(p, viewed));
          setCollapsedOne(index, viewed);
          v.set(file(index), viewed)
            .catch((err: unknown) => {
              console.error("couldn't mark the file", p, err);
              setCollapsedOne(index, !viewed);
            })
            .finally(() => settle(p));
        },
      }
    );
  });
  const viewedCount = () => {
    const v = fileViewing();
    return v ? props.files.filter((_, i) => v.viewed(i)).length : 0;
  };
  const collapsedViewed = new WeakSet<ParsedFile[]>();
  /** A new revision's lines aren't those a peek was opened on, unless it was on a deleted one. */
  createEffect(
    on(
      () => rangeParam(props.range),
      () => {
        const commit = peek.commit();
        if (commit !== undefined && !sideAt(commit)) peek.drop();
      },
      { defer: true },
    ),
  );
  const memory = useScrollMemory<Folds>({
    what: () => `${rangeParam(props.range)} ${mode()}`,
    virtualizer,
    margin,
    rows: () => view().rows,
    keyOf: (i) => rowKey(view().rows[i]!, i),
    folds: () => ({
      collapsed: [...collapsed()].map((i) => filePath(props.files[i]!.file)),
      expanded: props.files.flatMap((p) => {
        const gaps = expanded().get(p);
        return gaps ? [{ path: filePath(p.file), gaps }] : [];
      }),
      peek: peek.saved(),
    }),
    fold: ({ collapsed, expanded, peek: saved }) => {
      const files = props.files;
      collapsedViewed.add(files);
      setExpanded((m) => {
        const next = new Map(m);
        for (const p of files) next.delete(p);
        return next;
      });
      setCollapsed(new Set(files.flatMap((p, i) => (collapsed.includes(filePath(p.file)) ? [i] : []))));
      for (const { path, gaps } of expanded) {
        const p = files.find((p) => filePath(p.file) === path);
        if (p) void linesOf(p).then((ls) => ls && setExpanded((m) => new Map(m).set(p, gaps)));
      }
      peek.restore(saved);
    },
  });
  /** Viewed files start collapsed, once for each diff shown. */
  createEffect(() => {
    const v = fileViewing();
    const fs = props.files;
    if (!v || collapsedViewed.has(fs)) return;
    collapsedViewed.add(fs);
    setCollapsed(new Set(fs.flatMap((_, i) => (v.viewed(i) ? [i] : []))));
  });
  const spotOf: Names["spotOf"] = (index, side, line) => fileSpot(props.files[index]!.file, props.range, side, line);
  const nameOf: Names["nameOf"] = (index, side, line) =>
    anchor({ path: filePath(props.files[index]!.file), line: { side, line } });
  const allCollapsed = () => collapsed().size === props.files.length;
  const toggleAll = () => setCollapsed(allCollapsed() ? new Set<number>() : new Set(props.files.map((_, i) => i)));
  const location = useLocation();
  const target = createMemo(
    () => targetOf(location.hash),
    undefined,
    { equals: sameTarget },
  );
  /** The step that shows a line of a file that its rows don't, if one does. */
  const hiddenStep = (index: number, { side, line }: LineRef): Step | undefined => {
    const p = props.files[index]!;
    const blob = contextBlob(p);
    return blob === undefined
      ? undefined
      : stepTo(p, lines().get(blob), expanded().get(p) ?? noExpansion, side, line);
  };
  /** Draws a line that is in a collapsed file, or one step from a hunk. */
  const unfold = async (index: number, line: LineRef) => {
    setCollapsedOne(index, false);
    if (isDrawn(index, line)) return;
    await linesOf(props.files[index]!);
    const step = hiddenStep(index, line);
    if (step) await expandGap(index, step.gap, step.how);
  };
  const reveal = async (t: Target) => {
    if (t.line) await unfold(t.file, t.line);
    const { rows, fileRows } = view();
    const first = fileRows[t.file]!;
    let row = first;
    for (let i = first; t.line && i < rows.length && rows[i]!.kind !== "end"; i++) {
      if (isTarget(rows[i]!, t)) {
        row = i;
        break;
      }
    }
    if (row === first) return virtualizer.scrollToIndex(row, { align: "start" });
    bringIntoView(virtualizer, row);
  };
  createEffect(
    on(target, (t) => {
      if (t) requestAnimationFrame(() => {
        if (!memory.returning()) void reveal(t);
      });
    }),
  );
  const navigate = useNavigate();
  const { flashed, flash } = createFlash<Target>();
  const jump = (t: Target, line: LineRef) => {
    const to = anchor({ path: filePath(props.files[t.file]!.file), line });
    if (to === location.hash) void reveal(t);
    else navigate(`${location.pathname}${location.search}${to}`, { scroll: false });
    flash(t);
  };
  /** The line on each side of each row of a file, collapsed or not, by the rows it was read from. */
  const drawnLines = new WeakMap<Row[], Record<A.Side["kind"], ReadonlySet<number>>>();
  const isDrawn = (index: number, { side, line }: LineRef) => {
    const rows = content(props.files[index]!, index);
    const drawn = drawnLines.get(rows) ?? linesDrawn(rows);
    drawnLines.set(rows, drawn);
    return drawn[side.kind].has(line);
  };
  const sideAt = (commit: A.Oid): LineRef["side"] | undefined => {
    if (commit === props.range.to) return newSide;
    return commit === props.range.from ? oldSide : undefined;
  };
  const page: CodePage = {
    jump: ({ commit, path, line }) => {
      const side = sideAt(commit);
      if (!side) return undefined;
      const at = { side, line };
      const canShow = (i: number) => isDrawn(i, at) || hiddenStep(i, at) !== undefined;
      const file = props.files.findIndex((p, i) => pathOn(p.file, side) === path && canShow(i));
      return file < 0 ? undefined : () => jump({ file, line: at }, at);
    },
    visit: (href) => navigate(href, { scroll: false }),
  };
  let filterInput!: HTMLInputElement;
  const position = () => window.scrollY - margin();
  const rowTops = () => view().rows.map((_, i) => rowTop(i));
  const hunkRows = createMemo(() => view().rows.flatMap((r, i) => (r.kind === "hunk" ? [i] : [])));
  const scrollToRow = (row: number | undefined) => {
    if (row !== undefined) virtualizer.scrollToIndex(row, { align: "start" });
  };
  /** Acts on the file at the top of the screen, and keeps its header there. */
  const atCurrent = (act: (index: number) => void) => {
    const index = active();
    act(index);
    scrollToRow(view().fileRows[index]);
  };
  const toggleViewed = (index: number) => {
    const v = fileViewing();
    if (!v) throw new Error("toggle-viewed on a diff that doesn't offer ticking files viewed");
    v.set(index, !v.viewed(index));
  };
  const offersViewing = createMemo(() => fileViewing() !== undefined);
  createEffect(() => {
    if (offersViewing()) useActions({ Toggle_viewed: () => atCurrent(toggleViewed) });
  });
  useActions({
    Next_file: () => scrollToRow(after(view().fileRows, rowTops(), position())),
    Previous_file: () => scrollToRow(before(view().fileRows, rowTops(), position())),
    Next_hunk: () => scrollToRow(after(hunkRows(), rowTops(), position())),
    Previous_hunk: () => scrollToRow(before(hunkRows(), rowTops(), position())),
    Toggle_file: () => atCurrent(toggle),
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
    <CommentingContext.Provider value={commenting}>
    <ViewingContext.Provider value={fileViewing}>
    <NamesContext.Provider value={{ spotOf, nameOf, peek }}>
    <div class="files">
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
          <span class="diff-toolbar-start">
            <span>
              <b>{props.files.length}</b> {props.files.length === 1 ? "file" : "files"} changed
            </span>
            <IndexMark state={newIndex()?.state} note={oldNote()} />
          </span>
          <span class="diff-toolbar-end">
            <Show when={fileViewing()}>
              <span class="viewed-count">
                <b>{viewedCount()}</b> / {props.files.length} files viewed
              </span>
            </Show>
            <ModeSwitch mode={mode()} />
            <button class="button" onClick={toggleAll}>
              {allCollapsed() ? "Expand all" : "Collapse all"}
            </button>
          </span>
        </div>
        <div class={`diff diff-${mode()}`} ref={list}>
          <LineProbe
            probe={(el) => (probe = el)}
            chars={(el) => (probeChars = el)}
            text={(mode, el) => (probeText[mode] = el)}
          />
          <Show when={props.files.length === 0}>
            <div class="blank">
              <h2>No changes</h2>
              <p class="muted">The two sides of this revision are the same.</p>
            </div>
          </Show>
          <div style={{ height: `${virtualizer.getTotalSize()}px`, position: "relative" }}>
            <For each={virtualizer.getVirtualItems()}>
              {(item) => (
                <Show when={view().rows[item.index]} keyed>
                  {(row) => (
                    <div
                      class={measured(row) ? "row row-measured" : "row"}
                      data-index={item.index}
                      ref={(el) => measured(row) && virtualizer.measureElement(el)}
                      style={{
                        transform: `translateY(${item.start - virtualizer.options.scrollMargin}px)`,
                        height: measured(row) ? undefined : `${item.size}px`,
                      }}
                    >
                      <RowView
                        row={row}
                        toggle={toggle}
                        expand={expandGap}
                        colours={colours()}
                        target={target()}
                        flashed={flashed()}
                        mode={mode()}
                      />
                    </div>
                  )}
                </Show>
              )}
            </For>
          </div>
        </div>
      </div>
    </div>
    </NamesContext.Provider>
    </ViewingContext.Provider>
    </CommentingContext.Provider>
  );
}

/** Scrolls a row to the middle of the window, unless all of it is on screen already. */
export function bringIntoView(virtualizer: Virtualizer<Window, Element>, row: number) {
  const { start, end } = virtualizer.measurementsCache[row]!;
  const inView = start >= window.scrollY && end <= window.scrollY + window.innerHeight;
  if (!inView) virtualizer.scrollToIndex(row, { align: "center" });
}

/** Whether a row's height is measured rather than fixed. */
function measured(row: Row): boolean {
  switch (row.kind) {
    case "thread":
    case "pending":
    case "composer":
    case "line":
    case "pair":
      return true;
    case "file":
    case "hunk":
    case "tail":
    case "peek":
    case "note":
    case "end":
      return false;
  }
}

/** A line's place in its file, unique among the file's lines. */
function lineKey(l: Line | undefined): string {
  if (!l) return "";
  switch (l.type) {
    case "normal":
      return `${l.old}=${l.new_}`;
    case "add":
      return `+${l.new_}`;
    case "del":
      return `-${l.old}`;
  }
}

const lineKeys = new WeakMap<Row, string>();

/** A line's key, made once per row: the virtualizer asks for every row's key
    each time it lays them out. */
function textKey(row: Extract<Row, { kind: "line" | "pair" }>): string {
  let key = lineKeys.get(row);
  if (key === undefined) {
    key =
      row.kind === "line"
        ? `line ${row.file} ${lineKey(row.line)}`
        : `pair ${row.file} ${lineKey(row.pair.old)} ${lineKey(row.pair.new_)}`;
    lineKeys.set(row, key);
  }
  return key;
}

/** The virtualizer's key for a row: a measured row keeps its height by its
    own key wherever it moves, as files above it collapse or expand. Going back
    finds the row that was at the top by it too, so only rows too small to
    matter there go by their place. */
function rowKey(row: Row, index: number): string | number {
  switch (row.kind) {
    case "thread":
      return `thread ${row.thread.n}`;
    case "pending":
      return `pending ${row.pending.entry.id}`;
    case "composer":
      return "composer";
    case "peek":
      return "peek";
    case "line":
    case "pair":
      return textKey(row);
    case "file":
      return `file ${row.index}`;
    case "hunk":
    case "tail":
      return `${row.kind} ${row.file} ${row.gap}`;
    case "note":
    case "end":
      return index;
  }
}

/** Hidden lines drawn as the diff's are, unified and split, whose text the
    diff measures to know where its lines wrap. */
function LineProbe(props: {
  probe: (el: HTMLDivElement) => void;
  chars: (el: HTMLSpanElement) => void;
  text: (mode: DiffMode, el: HTMLSpanElement) => void;
}) {
  return (
    <div class="line-probe" aria-hidden="true" ref={props.probe}>
      <div class="line">
        <span class="no" />
        <span class="no" />
        <span class="marker" />
        <span class="text" ref={(el) => props.text("unified", el)}>
          <span class="probe-chars" ref={props.chars}>
            {"x".repeat(probeLength)}
          </span>
        </span>
      </div>
      <div class="line split-line">
        <span class="half">
          <span class="no" />
          <span class="marker" />
          <span class="text" ref={(el) => props.text("split", el)} />
        </span>
        <span class="half" />
      </div>
    </div>
  );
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

/** The first of the rows that starts below a position, by the rows' offsets. */
function after(rows: number[], tops: number[], at: number): number | undefined {
  return rows.find((r) => tops[r]! > at + 1);
}

/** The last of the rows that starts above a position, by the rows' offsets. */
function before(rows: number[], tops: number[], at: number): number | undefined {
  return rows.filter((r) => tops[r]! < at - 1).pop();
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

function FileHeader(props: { parsed: ParsedFile; index: number; collapsed: boolean; toggle: () => void }) {
  const f = () => props.parsed.file;
  const viewing = useContext(ViewingContext);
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

const oldSide: LineRef["side"] = { kind: "Old" };
const newSide: LineRef["side"] = { kind: "New" };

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
