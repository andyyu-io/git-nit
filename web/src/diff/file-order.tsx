import { batch, createEffect, createMemo, createSignal } from "solid-js";
import { filePath, type ParsedFile } from "../code/diffs";
import { isIndexed, type Heard } from "../code/index-follower";
import * as client from "../lib/client";
import { rangeParam, type Range } from "../lib/links";
import { placesIn, type FileOrder } from "./reading-order";

const storageKey = "file-order";

function preferred(): FileOrder {
  const stored = localStorage.getItem(storageKey);
  switch (stored) {
    case "dependencies":
      return "dependencies";
    case null:
    case "path":
      return "path";
    default:
      console.warn("unknown file order in local storage", stored);
      return "path";
  }
}

/** The order a diff's files are drawn in. The order by dependencies is read as
    soon as there is an index, so that switching to it is instant. One that was
    there when the diff was opened is used at once by whoever chose it last
    time; one that comes later waits for a click, so files don't move while
    they are read. [redraw] is given each change to make. */
export function createFileOrder(
  files: () => ParsedFile[],
  range: () => Range,
  index: () => Heard | undefined,
  redraw: (change: () => void) => void,
) {
  const [read, setRead] = createSignal<ReadonlyMap<string, readonly string[]>>(new Map());
  const [drawn, setDrawn] = createSignal<{ range: string; order: FileOrder }>();
  const asked = new Set<string>();
  let opened: { range: string; indexed: boolean } | undefined;
  const byUse = () => read().get(rangeParam(range()));
  const current = (): FileOrder => {
    const d = drawn();
    return byUse() && d?.range === rangeParam(range()) ? d.order : "path";
  };
  const readOrder = async ({ from, to }: Range, use: boolean) => {
    const name = rangeParam({ from, to });
    if (asked.has(name)) return;
    asked.add(name);
    try {
      const paths = await client.diffOrder(from, to);
      const add = () => setRead((orders) => new Map(orders).set(name, paths));
      if (!use || name !== rangeParam(range())) return void add();
      redraw(() =>
        batch(() => {
          add();
          setDrawn({ range: name, order: "dependencies" });
        }),
      );
    } catch (e) {
      console.warn("couldn't read the order of the files of", name, e);
      asked.delete(name);
    }
  };
  createEffect(() => {
    const heard = index();
    const r = range();
    if (heard?.commit !== r.to) return;
    const indexed = isIndexed(heard, r.to);
    if (opened?.range !== rangeParam(r)) opened = { range: rangeParam(r), indexed };
    if (indexed) void readOrder(r, opened.indexed && preferred() === "dependencies");
  });
  return {
    current,
    /** Whether the order by dependencies is read. */
    ready: () => byUse() !== undefined,
    /** Each file's place in the diff, in the order they are drawn. */
    places: createMemo((): number[] => {
      const paths = files().map((p) => filePath(p.file));
      const ordered = byUse();
      return ordered && current() === "dependencies" ? placesIn(paths, ordered) : paths.map((_, i) => i);
    }),
    choose: (order: FileOrder) => {
      localStorage.setItem(storageKey, order);
      redraw(() => setDrawn({ range: rangeParam(range()), order }));
    },
  };
}

export function OrderSwitch(props: { order: ReturnType<typeof createFileOrder> }) {
  const option = (order: FileOrder, label: string, title: string) => (
    <button
      class={props.order.current() === order ? "segment segment-active" : "segment"}
      aria-pressed={props.order.current() === order}
      disabled={order === "dependencies" && !props.order.ready()}
      title={title}
      onClick={() => props.order.choose(order)}
    >
      {label}
    </button>
  );
  return (
    <div class="file-order">
      <span class="muted">Order by</span>
      <span class="segmented">
        {option("path", "Path", "Files by path")}
        {option(
          "dependencies",
          "Dependencies",
          props.order.ready() ? "Each file after those it uses" : "Needs an index of this commit",
        )}
      </span>
    </div>
  );
}
