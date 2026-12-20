import { createMemo, createResource, createSignal, For, Match, onMount, Show, Switch } from "solid-js";
import { createWindowVirtualizer } from "@tanstack/solid-virtual";
import type * as A from "./api";
import * as client from "./client";
import { latestRevision, useReview } from "./review-page";

/** One row of the diff as it is drawn: every row has a fixed height, so the
    virtualizer never measures. */
type Row =
  | { kind: "file"; file: A.FileDiff; index: number }
  | { kind: "hunk"; hunk: A.Hunk }
  | { kind: "line"; line: A.DiffLine }
  | { kind: "note"; text: string };

const lineHeight = 20;
const fileHeight = 44;

function rowHeight(row: Row): number {
  switch (row.kind) {
    case "file":
      return fileHeight;
    case "hunk":
    case "line":
    case "note":
      return lineHeight;
  }
}

export function filePath(f: A.FileDiff): string {
  const v = f.new_ ?? f.old;
  if (!v) throw new Error("a file diff with neither side");
  return v.path;
}

function contentRows(f: A.FileDiff): Row[] {
  switch (f.changes.kind) {
    case "Binary":
      return [{ kind: "note", text: "Binary file not shown." }];
    case "Text":
      if (f.changes.value.length === 0) return [{ kind: "note", text: noLinesNote(f) }];
      return f.changes.value.flatMap((hunk): Row[] => [
        { kind: "hunk", hunk },
        ...hunk.lines.map((line): Row => ({ kind: "line", line })),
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

/** The rows of the diff, with collapsed files drawn as their header alone;
    and where each file's header is. */
function layout(diff: A.Diff, collapsed: ReadonlySet<number>): { rows: Row[]; fileRows: number[] } {
  const rows: Row[] = [];
  const fileRows: number[] = [];
  diff.files.forEach((file, index) => {
    fileRows.push(rows.length);
    rows.push({ kind: "file", file, index });
    if (!collapsed.has(index)) rows.push(...contentRows(file));
  });
  return { rows, fileRows };
}

export function Files() {
  const review = useReview();
  const [diff] = createResource(
    () => {
      const rev = latestRevision(review());
      return { base: rev.base, head: rev.head, key: `${rev.base}..${rev.head}` };
    },
    (rev) => client.diff(rev.base, rev.head),
  );
  return (
    <>
      <Show when={diff.error}>
        <p class="error">{String(diff.error)}</p>
      </Show>
      <Show when={diff.latest}>{(d) => <DiffView diff={d()} />}</Show>
    </>
  );
}

function DiffView(props: { diff: A.Diff }) {
  const [collapsed, setCollapsed] = createSignal<ReadonlySet<number>>(new Set());
  const view = createMemo(() => layout(props.diff, collapsed()));
  let list!: HTMLDivElement;
  const [margin, setMargin] = createSignal(0);
  onMount(() => setMargin(list.getBoundingClientRect().top + window.scrollY));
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
  const toggle = (index: number) =>
    setCollapsed((c) => {
      const next = new Set(c);
      if (!next.delete(index)) next.add(index);
      return next;
    });
  const goTo = (index: number) => {
    const row = view().fileRows[index];
    if (row !== undefined) virtualizer.scrollToIndex(row, { align: "start" });
  };
  return (
    <div class="files">
      <nav class="file-tree">
        <For each={props.diff.files}>
          {(f, i) => (
            <button class="file-link" onClick={() => goTo(i())} title={filePath(f)}>
              <span class={`file-status status-${f.status.kind.toLowerCase()}`} />
              {filePath(f)}
            </button>
          )}
        </For>
      </nav>
      <div class="diff" ref={list}>
        <Show when={props.diff.files.length === 0}>
          <p class="muted">No changes.</p>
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
                <RowView row={view().rows[item.index]!} collapsed={collapsed()} toggle={toggle} />
              </div>
            )}
          </For>
        </div>
      </div>
    </div>
  );
}

function RowView(props: { row: Row; collapsed: ReadonlySet<number>; toggle: (i: number) => void }) {
  return (
    <Switch>
      <Match when={props.row.kind === "file" && props.row}>
        {(r) => (
          <FileHeader file={r().file} collapsed={props.collapsed.has(r().index)} toggle={() => props.toggle(r().index)} />
        )}
      </Match>
      <Match when={props.row.kind === "hunk" && props.row}>
        {(r) => (
          <div class="line hunk">
            <span class="no" />
            <span class="no" />
            <span class="text">
              @@ -{r().hunk.old_start},{r().hunk.old_count} +{r().hunk.new_start},{r().hunk.new_count} @@ {r().hunk.heading}
            </span>
          </div>
        )}
      </Match>
      <Match when={props.row.kind === "line" && props.row}>{(r) => <LineView line={r().line} />}</Match>
      <Match when={props.row.kind === "note" && props.row}>
        {(r) => <div class="line note muted">{r().text}</div>}
      </Match>
    </Switch>
  );
}

function FileHeader(props: { file: A.FileDiff; collapsed: boolean; toggle: () => void }) {
  const f = () => props.file;
  return (
    <div class="file-header">
      <button class="collapse" onClick={() => props.toggle()} title={props.collapsed ? "Expand" : "Collapse"}>
        {props.collapsed ? "▸" : "▾"}
      </button>
      <Show when={f().status.kind === "Renamed" || f().status.kind === "Copied"}>
        <code class="muted">{f().old?.path} →</code>
      </Show>
      <code class="file-path">{filePath(f())}</code>
    </div>
  );
}

function LineView(props: { line: A.DiffLine }) {
  const l = props.line;
  switch (l.kind) {
    case "Context":
      return (
        <div class="line">
          <span class="no">{l.value.old}</span>
          <span class="no">{l.value.new_}</span>
          <span class="text"> {l.value.text}</span>
        </div>
      );
    case "Added":
      return (
        <div class="line added">
          <span class="no" />
          <span class="no">{l.value.n}</span>
          <span class="text">+{l.value.text}</span>
        </div>
      );
    case "Deleted":
      return (
        <div class="line deleted">
          <span class="no">{l.value.n}</span>
          <span class="no" />
          <span class="text">-{l.value.text}</span>
        </div>
      );
  }
}
