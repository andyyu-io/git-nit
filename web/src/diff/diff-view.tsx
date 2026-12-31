import { batch, createEffect, createMemo, createSignal, on, onMount, Show } from "solid-js";
import { useLocation, useNavigate, useSearchParams } from "@solidjs/router";
import type * as A from "../api";
import { bringIntoView } from "../ui/bring-into-view";
import { createCollapsedFiles } from "./collapsed-files";
import { createCommenting } from "./commenting";
import { DiffContext } from "./diff-context";
import { RowView } from "./diff-row-view";
import {
  rowHeight,
  rowFile,
  oldSide,
  newSide,
  fileAt,
  layout,
  sameTarget,
  isTarget,
  hasUnresolved,
  measured,
  rowKey,
  unresolved,
  type Row,
  type DiffMode,
  type Target,
} from "./diff-rows";
import { followIndexes } from "./diff-indexes";
import { DiffToolbar } from "./diff-toolbar";
import { createFileColours } from "./file-colours";
import { createFileOrder } from "./file-order";
import { createFileRows } from "./file-rows";
import { FileTree } from "./file-tree";
import { filePath, pathOn, type ParsedFile } from "../code/diffs";
import { createExpansions, type SavedExpansion } from "./expansions";
import { choice } from "../lib/choice";
import { createFlash } from "../lib/flash";
import { listen } from "../lib/listen";
import { createLineWidth } from "./line-width";
import { useActions } from "../ui/keymap";
import { anchor, file as fileUrl, parseAnchor, rangeParam, type LineName, type LineRef, type Range } from "../lib/links";
import type { CodePage } from "../code/look-up";
import { withAfter } from "../code/peek-layout";
import type { Spot } from "../code/names";
import { createPeek, type SavedPeek } from "../code/peek";
import { Keyed } from "../ui/keyed";
import { createRowVirtualizer } from "../ui/row-virtualizer";
import { useScrollMemory } from "../ui/scroll-memory";
import { createNotes } from "./notes";
import { rowToKeep, samePlaces, type Drawn, type Seen } from "./same-place";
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

/** Whether a row takes over the elements of another with its key: a thread does,
    as someone may be writing a reply in it. */
const sameElements = (a: Row | undefined, b: Row | undefined) =>
  a === b || (a?.kind === "thread" && b?.kind === "thread" && a.thread.review === b.thread.review);

function filePage(file: A.FileDiff, range: Range): string | undefined {
  const version = file.new_ ?? file.old!;
  switch (version.mode.kind) {
    case "Regular":
    case "Executable":
    case "Symlink":
      return fileUrl(file.new_ ? range.to : range.from, version.path);
    case "Submodule":
      return undefined;
  }
}

/** What of a diff is folded and unfolded, by path, and the peek open in it. */
type Folds = { collapsed: string[]; expanded: SavedExpansion[]; peek?: SavedPeek };

export function DiffView(props: {
  files: ParsedFile[];
  /** The commits the files are compared between. */
  range: Range;
  /** Names what the files are the diff of. Other files under the same name are
      a push, which keeps the place; another name is another diff. */
  of: string;
  threads: readonly A.Thread[];
  drafting?: Drafting;
  viewing?: Viewing;
}) {
  /** The same list until it is read again, as a new one means that someone wrote. */
  const threads = createMemo(() => props.threads);
  const collapsed = createCollapsedFiles(() => props.files);
  const [active, setActive] = createSignal(0);
  const expansions = createExpansions(() => props.files);
  const [search] = useSearchParams();
  const location = useLocation();
  const mode = () => diffMode(search.diff);
  const { commenting, box, move } = createCommenting(
    () => props.files,
    () => props.drafting,
  );
  const notesOn = createNotes(
    threads,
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
  const colours = createFileColours(() => props.files);
  let list!: HTMLDivElement;
  const lineWidth = createLineWidth(mode);
  const { virtualizer, margin } = createRowVirtualizer({
    rows: () => view().rows,
    keyOf: rowKey,
    height: (row) => rowHeight(row, lineWidth.columns()),
    list: () => list,
  });
  /** Where a row starts, below the top of the diff, as laid out so far. */
  const rowTop = (row: number) => virtualizer.measurementsCache[row]!.start - margin();
  const track = () => setActive(order.places()[fileAt(headerRows().map(rowTop), window.scrollY - margin())] ?? 0);
  onMount(() => listen(window, "scroll", track, { passive: true }));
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
      colours.load(index);
      expansions.load(index);
      indexes.readNames(props.files[index]!.file);
    }
  });
  /** A thread in a gap is drawn once the gap's lines are fetched, so its file can't wait to be scrolled to. */
  createEffect(() => {
    props.files.forEach((p, index) => {
      if (unresolved(notesOn(p, index)).length > 0) expansions.load(index);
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
    scrolled: () => look(),
    fold: (folds) => {
      expansions.restore(folds.expanded);
      collapsed.restore(folds.collapsed);
      peek.restore(folds.peek);
    },
  });
  /** What was drawn last, the rows on screen and how far each is from the
      window's top, in px; no rows when the page is at its top. The first row is
      the first to start on screen, if one does. */
  let last:
    | (Drawn & { threads: readonly A.Thread[]; seen?: Seen; offsets: number[]; of: string })
    | undefined;
  /** What was drawn before the last push or comment, while its place is held:
      lines that are fetched since may have what was read. */
  let keeping: typeof last;
  const look = () => {
    const y = window.scrollY;
    const rows = view().rows;
    const starts = virtualizer.measurementsCache;
    /** Rows that aren't laid out yet are looked at again once they are. */
    const laid = y > 0 && starts.length === rows.length ? rows.length : 0;
    const end = firstFrom(laid, (i) => starts[i]!.start >= y + window.innerHeight);
    const first = Math.max(0, Math.min(end - 1, firstFrom(laid, (i) => starts[i]!.start >= y)));
    const offsets = first < end ? starts.slice(first, end).map((m) => m.start - y) : [];
    const seen = first < end ? { first, last: end - 1 } : undefined;
    last = { files: props.files, threads: threads(), rows, seen, offsets, of: props.of };
  };
  /** Folds a new diff's files as they were in the last, and moves the comment box to its lines. */
  const carry = (before: Drawn) => {
    const files = props.files;
    const { files: to, span } = samePlaces(before, { files, rows: view().rows });
    batch(() => {
      before.files.forEach((was, i) => {
        const place = to[i];
        if (place === undefined) return;
        const now = files[place]!;
        /** One ticked viewed opens when it changes, as its tick goes. */
        const reopens = props.viewing?.viewed(was.file) && !props.viewing.viewed(now.file);
        if (now === was || reopens) return;
        collapsed.carry(was, now);
        expansions.carry(was, now);
      });
      const box = move(span);
      if (box) void expansions.show(box.file, { side: box.side, line: box.last });
    });
  };
  /** Keeps what is read where it is on screen, now that the diff under it is another. */
  const keepSeen = ({ seen, offsets, ...before }: NonNullable<typeof last>) => {
    if (!seen) {
      /** A line named in the URL is gone to again when its file moves, unless a place is held. */
      if (before.files !== props.files && window.scrollY <= 0) memory.stay({ kind: "above", y: 0 });
      return;
    }
    const { rows } = view();
    const kept = rowToKeep(before.rows.length, seen, samePlaces(before, { files: props.files, rows }).row);
    if (!kept) return;
    const offset = offsets[kept.was - seen.first] ?? (kept.was < seen.first ? 0 : offsets.at(-1)!);
    memory.stay({ kind: "row", key: rowKey(rows[kept.now]!, kept.now), offset });
  };
  /** After each layout. One effect, as what was drawn last has to be read
      before it is replaced. A push, or someone's comment, keeps the place. */
  createEffect(
    on(
      [() => props.files, threads, () => view().rows, margin, () => virtualizer.getTotalSize()],
      ([files, written]) => {
        const before = last?.of === props.of ? last : undefined;
        const pushed = before && before.files !== files;
        if (pushed) carry(before);
        if (pushed || (before && before.threads !== written)) keeping = before;
        else if (!before || !memory.returning()) keeping = undefined;
        if (keeping && (keeping === before || last?.rows !== view().rows)) keepSeen(keeping);
        look();
        track();
      },
    ),
  );
  onMount(() => listen(window, "scroll", look, { passive: true }));
  collapsed.start(() => (index) => {
    const p = props.files[index]!;
    return p.file.generated && !hasUnresolved(notesOn(p, index));
  });
  collapsed.start(() => viewed.ticks()?.viewed);
  const spotOf = (index: number, side: A.Side, line: number) => fileSpot(props.files[index]!.file, props.range, side, line);
  const pageOf = (index: number) => filePage(props.files[index]!.file, props.range);
  const nameOf = (index: number, side: A.Side, line: number) =>
    anchor({ path: filePath(props.files[index]!.file), line: { side, line } });
  const target = createMemo(() => targetOf(location.hash), undefined, { equals: sameTarget });
  /** Draws a line that is in a collapsed file, or one step from a hunk. */
  const unfold = async (index: number, line: LineRef) => {
    collapsed.set(index, false);
    if (!isDrawn(index, line)) await expansions.show(index, line);
  };
  const reveal = async (t: Target) => {
    if (t.line) await unfold(t.file, t.line);
    const row = view().rows.findIndex((r) => isTarget(r, t));
    if (row < 0) scrollToRow(view().fileRows[t.file]);
    else bringIntoView(virtualizer, row);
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
  const threadsLeft = (index: number) => unresolved(notesOn(props.files[index]!, index)).length;
  return (
    <DiffContext.Provider value={{ commenting, viewing: viewed.ticks, threadsLeft, pageOf, spotOf, nameOf, peek }}>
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
              <Keyed each={virtualizer.getVirtualItems()} by={(item) => item.key as string | number}>
                {(item) => {
                  /** Until the virtualizer has laid out a change, its places are those of the rows before it. */
                  const row = createMemo<Row>((last) => {
                    const { index, key } = item();
                    const r = view().rows[index];
                    return r && rowKey(r, index) === key ? r : last;
                  }, view().rows[item().index]!);
                  const drawn = createMemo(row, undefined, { equals: sameElements });
                  return (
                    <div
                      class={measured(row()) ? "row row-measured" : "row"}
                      data-index={item().index}
                      ref={(el) => measured(row()) && virtualizer.measureElement(el)}
                      style={{
                        transform: `translateY(${item().start - virtualizer.options.scrollMargin}px)`,
                        height: measured(row()) ? undefined : `${item().size}px`,
                      }}
                    >
                      <Show when={drawn()} keyed>
                        <RowView
                          row={row()}
                          toggle={collapsed.toggle}
                          expand={expansions.expand}
                          colours={colours.of}
                          target={target()}
                          flashed={flashed()}
                          mode={mode()}
                        />
                      </Show>
                    </div>
                  );
                }}
              </Keyed>
            </div>
          </div>
        </div>
      </div>
    </DiffContext.Provider>
  );
}

/** The first of n numbers from 0 that passes a test, when all after it do; n if none does. */
function firstFrom(n: number, passes: (i: number) => boolean): number {
  let from = 0;
  let to = n;
  while (from < to) {
    const middle = (from + to) >> 1;
    if (passes(middle)) to = middle;
    else from = middle + 1;
  }
  return from;
}

/** The first of the rows that starts below a position, by the rows' offsets. */
function after(rows: number[], tops: number[], at: number): number | undefined {
  return rows.find((r) => tops[r]! > at + 1);
}

/** The last of the rows that starts above a position, by the rows' offsets. */
function before(rows: number[], tops: number[], at: number): number | undefined {
  return rows.filter((r) => tops[r]! < at - 1).pop();
}
