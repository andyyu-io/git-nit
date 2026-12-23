import { createMemo, createSignal, For, Match, Switch } from "solid-js";
import { filePath, type ParsedFile } from "../code/diffs";
import { ChevronIcon, FileStatusIcon, FolderIcon } from "../ui/icons";
import { useActions } from "../ui/keymap";
import { anchor } from "../lib/links";
import { OrderSwitch, type createFileOrder } from "./file-order";
import { treeRows, type TreeRow } from "./tree";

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

/** The diff's files as a tree of directories, with a box to filter them. */
export function FileTree(props: { files: ParsedFile[]; order: ReturnType<typeof createFileOrder>; active: number }) {
  const [filter, setFilter] = createSignal("");
  let filterInput!: HTMLInputElement;
  useActions({ Filter_files: () => filterInput.focus() });
  const shown = () =>
    props.order
      .places()
      .map((index) => ({ p: props.files[index]!, index }))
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
    <nav class="file-tree">
      <OrderSwitch order={props.order} />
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
                {(f) => <TreeFile row={f()} active={props.active === f().leaf.index} />}
              </Match>
            </Switch>
          )}
        </For>
      </div>
    </nav>
  );
}
