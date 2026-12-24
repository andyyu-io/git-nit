import { createEffect, createMemo, createSignal, For, on, onMount, Show } from "solid-js";
import { createWindowVirtualizer } from "@tanstack/solid-virtual";
import { useLocation, useNavigate, useSearchParams } from "@solidjs/router";
import type * as A from "../api";
import { bringIntoView } from "../ui/bring-into-view";
import { createCollapsedFiles } from "./collapsed-files";
import { createCommenting } from "./commenting";
import { DiffContext } from "./diff-context";
import { RowView } from "./diff-row-view";
import type { FileColours } from "./line-view";
import {
  rowHeight,
  wrappedHeight,
  rowFile,
  oldSide,
  newSide,
  fileAt,
  layout,
  sameTarget,
  isTarget,
  keptBy,
  measured,
  rowKey,
  type Row,
  type DiffMode,
  type Target,
} from "./diff-rows";
import { followIndexes } from "./diff-indexes";
import { DiffToolbar } from "./diff-toolbar";
import { createFileOrder } from "./file-order";
import { createFileRows } from "./file-rows";
import { FileTree } from "./file-tree";
import { filePath, pathOn, type ParsedFile } from "../code/diffs";
import { createExpansions, type SavedExpansion } from "./expansions";
import { highlights } from "../highlight/highlight";
import { choice } from "../lib/choice";
import { createFlash } from "../lib/flash";
import { listen } from "../lib/listen";
import { createLineWidth } from "./line-width";
import { useActions } from "../ui/keymap";
import { anchor, parseAnchor, rangeParam, type LineName, type LineRef, type Range } from "../lib/links";
import type { CodePage } from "../code/look-up";
import { withAfter } from "../code/peek-layout";
import type { Spot } from "../code/names";
import { createPeek, type SavedPeek } from "../code/peek";
import { useScrollMemory } from "../ui/scroll-memory";
import { createNotes } from "./notes";
import { createViewedFiles, type Viewing } from "./viewed-files";
import type { Drafting } from "../threads/draft";

/** The mode a link asks for with ?diff=; unified when it doesn't say. */
const diffMode = (param: string | string[] | undefined): DiffMode =>
  choice("diff mode in the URL", param, ["unified", "split"]);

function fileSpot(file: A.FileDiff, range: Range, side: A.Side, line: number): Spot {
  switch (side.kind) {
    case "Old":
      return { commit: range.from, path: file.old!.path, line };
    case "New":
      return { commit: range.to, path: file.new_!.path, line };
  }
}

/** What of a diff is folded and unfolded, by path, and the peek open in it. */
type Folds = { collapsed: string[]; expanded: SavedExpansion[]; peek?: SavedPeek };

export function DiffView(props: {
  files: ParsedFile[];
  /** The commits the files are compared between. */
  range: Range;
  threads: readonly A.Thread[];
  drafting?: Drafting;
  viewing?: Viewing;
}) {
  const collapsed = createCollapsedFiles(() => props.files);
  const [active, setActive] = createSignal(0);
  const expansions = createExpansions(() => props.files);
  const [search] = useSearchParams();
  const mode = () => diffMode(search.diff);
  const { commenting, box } = createCommenting(
    () => props.files,
    () => props.drafting,
  );
  const notesOn = createNotes(
    () => props.threads,
    () => props.drafting,
    box,
  );
  const { rowsOf, draws } = createFileRows(mode, (p, index) => ({ ...expansions.of(p), notes: notesOn(p, index) }));
  const targetOf = (name: LineName): Target | undefined => {
    const paths = props.files.map((p) => filePath(p.file));
    const a = parseAnchor(name, new Set(paths));
    return a && { file: paths.indexOf(a.path), line: a.line };
  };
  const rowOf = (name: LineName): Row | undefined => {
    const at = targetOf(name);
    return at && rowsOf(props.files[at.file]!, at.file).find((r) => isTarget(r, at));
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
    const rows = rowsOf(p, index);
    const at = peeked();
    const row = peekRow();
    if (!at || !row || at.file !== index) return rows;
    const under = rows.findIndex((r) => isTarget(r, at));
    return under < 0 ? rows : withAfter(rows, under, row);
  };
  const indexes = followIndexes(() => props.range);
  const order = createFileOrder(
    () => props.files,
    () => props.range,
    indexes.to,
    (change) => keepingPlace(change),
  );
  const view = createMemo(() => layout(props.files, order.places(), collapsed.indexes(), withPeek));
  /** The row of each file's header, in the order they are drawn. */
  const headerRows = () => order.places().map((index) => view().fileRows[index]!);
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
  const lineWidth = createLineWidth(mode);
  const estimate = (row: Row): number => {
    const width = lineWidth.columns();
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
  const track = () => setActive(order.places()[fileAt(headerRows().map(rowTop), window.scrollY - margin())] ?? 0);
  onMount(() => {
    setMargin(list.getBoundingClientRect().top + window.scrollY);
    listen(window, "scroll", track, { passive: true });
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
  onMount(() => listen(window, "scroll", keepTopRow, { passive: true }));
  /** Makes a change that moves files, keeping the row at the top in place, or
      the header of its file for a row that has no key of its own. */
  const keepingPlace = (change: () => void) => {
    keepTopRow();
    const row = topRow === undefined || memory.returning() ? undefined : view().rows[topRow];
    const header = view().fileRows[active()];
    const top = row && (rowFile(row) === undefined ? view().rows[header!]! : row);
    const key = top && rowKey(top, 0);
    change();
    if (key !== undefined) scrollToRow(view().rows.findIndex((r, i) => rowKey(r, i) === key));
    track();
  };
  /** When lines wrap at a new width, every height measured is wrong: forget
      them, measure the rows drawn again, and keep the row at the top in place. */
  createEffect(
    on(lineWidth.columns, (_, before) => {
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
      expansions.load(index);
      indexes.readNames(props.files[index]!.file);
    }
  });
  /** A thread in a gap is drawn once the gap's lines are fetched, so its file can't wait to be scrolled to. */
  createEffect(() => {
    props.files.forEach((p, index) => {
      if (notesOn(p, index).some((n) => keptBy(n.row).length > 0)) expansions.load(index);
    });
  });
  const viewed = createViewedFiles(
    () => props.files,
    () => props.viewing,
    collapsed.set,
  );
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
      collapsed: collapsed.saved(),
      expanded: expansions.saved(),
      peek: peek.saved(),
    }),
    fold: (folds) => {
      expansions.restore(folds.expanded);
      collapsed.restore(folds.collapsed);
      peek.restore(folds.peek);
    },
  });
  collapsed.start(() => viewed.ticks()?.viewed);
  const spotOf = (index: number, side: A.Side, line: number) => fileSpot(props.files[index]!.file, props.range, side, line);
  const nameOf = (index: number, side: A.Side, line: number) =>
    anchor({ path: filePath(props.files[index]!.file), line: { side, line } });
  const location = useLocation();
  const target = createMemo(() => targetOf(location.hash), undefined, { equals: sameTarget });
  /** Draws a line that is in a collapsed file, or one step from a hunk. */
  const unfold = async (index: number, line: LineRef) => {
    collapsed.set(index, false);
    if (!isDrawn(index, line)) await expansions.show(index, line);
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
  const isDrawn = (index: number, line: LineRef) => draws(props.files[index]!, index, line);
  const sideAt = (commit: A.Oid): LineRef["side"] | undefined => {
    if (commit === props.range.to) return newSide;
    return commit === props.range.from ? oldSide : undefined;
  };
  const page: CodePage = {
    jump: ({ commit, path, line }) => {
      const side = sideAt(commit);
      if (!side) return undefined;
      const at = { side, line };
      const canShow = (i: number) => isDrawn(i, at) || expansions.canShow(i, at);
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
    const v = viewed.ticks();
    if (!v) throw new Error("toggle-viewed on a diff that doesn't offer ticking files viewed");
    v.set(index, !v.viewed(index));
  };
  const offersViewing = createMemo(() => viewed.ticks() !== undefined);
  createEffect(() => {
    if (offersViewing()) useActions({ Toggle_viewed: () => atCurrent(toggleViewed) });
  });
  useActions({
    Next_file: () => scrollToRow(after(headerRows(), rowTops(), position())),
    Previous_file: () => scrollToRow(before(headerRows(), rowTops(), position())),
    Next_hunk: () => scrollToRow(after(hunkRows(), rowTops(), position())),
    Previous_hunk: () => scrollToRow(before(hunkRows(), rowTops(), position())),
    Toggle_file: () => atCurrent(collapsed.toggle),
  });
  return (
    <DiffContext.Provider value={{ commenting, viewing: viewed.ticks, spotOf, nameOf, peek }}>
      <div class="files">
        <FileTree files={props.files} order={order} active={active()} />
        <div class="diff-column">
          <DiffToolbar
            files={props.files.length}
            index={indexes.to()}
            indexNote={indexes.note()}
            viewed={viewed}
            collapsed={collapsed}
            mode={mode()}
          />
          <div class={`diff diff-${mode()}`} ref={list}>
            <lineWidth.Probe />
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
                          toggle={collapsed.toggle}
                          expand={expansions.expand}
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
    </DiffContext.Provider>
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
