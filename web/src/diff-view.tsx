import { createEffect, createMemo, createSignal, For, on, onCleanup, onMount, Show } from "solid-js";
import { createWindowVirtualizer } from "@tanstack/solid-virtual";
import { A as Link, useLocation, useNavigate, useSearchParams } from "@solidjs/router";
import type * as A from "./api";
import { blobText } from "./blobs";
import { bringIntoView } from "./bring-into-view";
import {
  CommentingContext,
  ViewingContext,
  NamesContext,
  RowView,
  type Commenting,
  type FileViewing,
  type Names,
  type FileColours,
} from "./diff-row-view";
import {
  rowHeight,
  wrappedHeight,
  rowFile,
  oldSide,
  newSide,
  contentRows,
  layout,
  sameTarget,
  isTarget,
  linesDrawn,
  measured,
  rowKey,
  type Row,
  type DiffMode,
  type Span,
  type Note,
  type Context,
  type Target,
} from "./diff-rows";
import { FileTree } from "./file-tree";
import {
  expand,
  filePath,
  gaps,
  lineNo,
  pathOn,
  splitLines,
  stepTo,
  type Expand,
  type Expansion,
  type GapIndex,
  type ParsedFile,
  type Step,
} from "./diffs";
import { highlights } from "./highlight";
import { createFlash } from "./flash";
import { readNames } from "./file-names";
import { followIndex, isIndexed } from "./index-follower";
import { IndexMark } from "./index-mark";
import { useActions } from "./keymap";
import { anchor, parseAnchor, rangeParam, withParam, type LineName, type LineRef, type Range } from "./links";
import type { CodePage } from "./look-up";
import { withAfter, type Spot } from "./names";
import { createPeek, type SavedPeek } from "./peek";
import { useScrollMemory } from "./scroll-memory";
import type { Viewing } from "./review-page";
import { currentLines, pendingThreads, type Drafting } from "./threads";

/** What the diff's lines measure on screen, read from hidden lines drawn as
    theirs are: the width a line's text has in each mode, and a character's width. */
type Geometry = { text: Record<DiffMode, number>; ch: number };

const sameGeometry = (a: Geometry | undefined, b: Geometry | undefined) =>
  a?.text.unified === b?.text.unified && a?.text.split === b?.text.split && a?.ch === b?.ch;

/** The characters the probe line holds to measure one character's width. */
const probeLength = 64;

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

/** Lines being picked by dragging from a line's comment button: where the
    drag started and the line it is over now. */
type Picking = { file: number; side: A.Side; from: number; to: number };

const spanOf = (p: Picking): Span => ({
  file: p.file,
  side: p.side,
  first: Math.min(p.from, p.to),
  last: Math.max(p.from, p.to),
});

function fileSpot(file: A.FileDiff, range: Range, side: A.Side, line: number): Spot {
  switch (side.kind) {
    case "Old":
      return { commit: range.from, path: file.old!.path, line };
    case "New":
      return { commit: range.to, path: file.new_!.path, line };
  }
}

/** What of a diff is folded and unfolded, by path, and the peek open in it. */
type Folds = { collapsed: string[]; expanded: { path: string; gaps: Expansion }[]; peek?: SavedPeek };

export function DiffView(props: {
  files: ParsedFile[];
  /** The commits the files are compared between. */
  range: Range;
  threads: readonly A.Thread[];
  drafting?: Drafting;
  viewing?: Viewing;
}) {
  const [collapsed, setCollapsed] = createSignal<ReadonlySet<number>>(new Set());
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
  /** A new patchset's lines aren't those a peek was opened on, unless it was on a deleted one. */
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
  });
  return (
    <CommentingContext.Provider value={commenting}>
    <ViewingContext.Provider value={fileViewing}>
    <NamesContext.Provider value={{ spotOf, nameOf, peek }}>
    <div class="files">
      <FileTree files={props.files} active={active()} />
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
              <p class="muted">The two sides of this patchset are the same.</p>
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

/** The first of the rows that starts below a position, by the rows' offsets. */
function after(rows: number[], tops: number[], at: number): number | undefined {
  return rows.find((r) => tops[r]! > at + 1);
}

/** The last of the rows that starts above a position, by the rows' offsets. */
function before(rows: number[], tops: number[], at: number): number | undefined {
  return rows.filter((r) => tops[r]! < at - 1).pop();
}

/** The blob whose lines fill a file's gaps: its new side, where it has an old
    side too and so can have unchanged lines the diff leaves out. */
function contextBlob(p: ParsedFile): A.BlobId | undefined {
  const f = p.file;
  if (f.changes.kind === "Binary" || p.hunks.length === 0 || !f.old || !f.new_) return undefined;
  return f.new_.blob;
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
