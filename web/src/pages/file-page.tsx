import { createEffect, createMemo, createResource, createSignal, For, Match, on, onMount, Show, Switch } from "solid-js";
import { createWindowVirtualizer } from "@tanstack/solid-virtual";
import { A as Link, useLocation, useNavigate, useParams } from "@solidjs/router";
import type * as A from "../api";
import { blobText } from "../lib/blobs";
import * as client from "../lib/client";
import { splitLines } from "../code/diffs";
import { createFlash } from "../lib/flash";
import { readNames } from "../code/file-names";
import { bringIntoView } from "../ui/bring-into-view";
import { shortOid } from "../lib/format";
import { highlights } from "../highlight/highlight";
import * as links from "../lib/links";
import { followIndex, isIndexed } from "../code/index-follower";
import { IndexMark } from "../code/index-mark";
import type { CodePage } from "../code/look-up";
import { peekHeight, withAfter } from "../code/names";
import { createPeek } from "../code/peek";
import { PeekView } from "../code/peek-view";
import { pointing } from "../code/pointing";
import { useScrollMemory } from "../ui/scroll-memory";
import { Text } from "../code/text";
import { Message } from "../ui/ui";

type Loaded = { version: A.FileVersion; text: string };

/** A file as it is at a commit, to read. */
export function FilePage() {
  const params = useParams();
  const [file] = createResource(
    () => ({ oid: params.oid!, path: decodeURIComponent(params.path!) }),
    async ({ oid, path }): Promise<Loaded> => {
      const version = await client.file(oid, path);
      return { version, text: await blobText(version.blob) };
    },
  );
  const index = followIndex(() => params.oid!, "view");
  createEffect(() => {
    const f = file.error ? undefined : file();
    if (f && isIndexed(index(), params.oid!)) void readNames(params.oid!, f.version.path);
  });
  return (
    <main class="page file-page">
      <Show when={file.error}>
        <p class="error">
          <Message text={String(file.error)} />
        </p>
      </Show>
      <Show when={!file.error && file()} keyed>
        {(f) => (
          <>
            <header class="file-page-header">
              <code>{f.version.path}</code>
              <span class="muted">
                at{" "}
                <Link href={links.commit(params.oid!)} class="oid-link">
                  <code class="oid">{shortOid(params.oid!)}</code>
                </Link>
              </span>
              <IndexMark state={index()?.state} commit={index()?.commit} />
            </header>
            <Show when={!f.text.includes("\0")} fallback={<p class="muted">Binary file not shown.</p>}>
              <Lines commit={params.oid!} file={f} />
            </Show>
          </>
        )}
      </Show>
    </main>
  );
}

const lineHeight = 24;

/** A line, by its number from 1, or the peek under one. */
type Row = number | "peek";

function Lines(props: { commit: A.Oid; file: Loaded }) {
  const path = props.file.version.path;
  const location = useLocation();
  const lines = createMemo(() => splitLines(props.file.text));
  const [colours] = createResource(() => props.file.version, highlights);
  const target = () => links.parseFileLine(location.hash);
  let list!: HTMLDivElement;
  const lineRows = createMemo((): readonly Row[] => lines().map((_, i) => i + 1));
  const rowOf = (name: links.LineName): Row | undefined => {
    const line = links.parseFileLine(name);
    return line !== undefined && line <= lines().length ? line : undefined;
  };
  const peek = createPeek<Row>({
    page: () => page,
    rows: () => rows(),
    rowOf,
    below: () => rows()[rows().indexOf("peek") + 1],
    element: (index) => list.querySelector<HTMLElement>(`:scope > [data-index="${index}"]`) ?? undefined,
  });
  /** The number of a line is also where the row after it goes. */
  const rows = createMemo((): readonly Row[] => {
    const name = peek.line();
    const under = name === undefined ? undefined : rowOf(name);
    return typeof under === "number" ? withAfter(lineRows(), under - 1, "peek") : lineRows();
  });
  const indexOf = (line: number) => rows().indexOf(line);
  const [margin, setMargin] = createSignal(0);
  const virtualizer = createWindowVirtualizer({
    get count() {
      return rows().length;
    },
    estimateSize: (i) => (rows()[i] === "peek" ? peekHeight : lineHeight),
    get getItemKey() {
      const all = rows();
      return (i: number) => all[i]!;
    },
    get scrollMargin() {
      return margin();
    },
    overscan: 30,
  });
  onMount(() => setMargin(list.getBoundingClientRect().top + window.scrollY));
  const memory = useScrollMemory({
    what: () => links.file(props.commit, path),
    virtualizer,
    margin,
    rows,
    keyOf: (i) => rows()[i]!,
    folds: peek.saved,
    fold: peek.restore,
  });
  const { flashed, flash } = createFlash<number>();
  const reveal = (line: number) => {
    bringIntoView(virtualizer, indexOf(line));
    flash(line);
  };
  createEffect(
    on([target, margin], ([line]) => {
      if (line === undefined || line > lines().length) return;
      requestAnimationFrame(() => memory.returning() || reveal(line));
    }),
  );
  const navigate = useNavigate();
  const visit = (href: string) => navigate(href, { scroll: false });
  const page: CodePage = {
    jump: (to) => {
      if (to.commit !== props.commit || to.path !== path) return undefined;
      return () => (target() === to.line ? reveal(to.line) : visit(links.file(to.commit, path, to.line)));
    },
    visit,
  };
  const lineClass = (line: number) =>
    ["line", target() === line && "line-target", flashed() === line && "line-flash"].filter(Boolean).join(" ");
  const lineView = (line: number) => (
    <div class={lineClass(line)}>
      <a class="no" href={links.fileLine(line)} bool:noscroll={true}>
        {line}
      </a>
      <Text
        text={lines()[line - 1]!}
        highlights={colours()}
        line={line}
        open={peek.nameIn(links.fileLine(line))}
        pointing={pointing(
          () => ({ commit: props.commit, path, line }),
          (e, at) => peek.click(e, at, links.fileLine(line)),
        )}
      />
    </div>
  );
  return (
    <div ref={list} class="file-lines" style={{ height: `${virtualizer.getTotalSize()}px` }}>
      <For each={virtualizer.getVirtualItems()}>
        {(item) => (
          <Show when={rows()[item.index]} keyed>
            {(row) => (
              <div
                ref={(el) => queueMicrotask(() => virtualizer.measureElement(el))}
                data-index={item.index}
                class="file-line"
                style={{ transform: `translateY(${item.start - margin()}px)` }}
              >
                <Switch>
                  <Match when={row === "peek"}>
                    <PeekView peek={peek} />
                  </Match>
                  <Match when={typeof row === "number" && row}>{(line) => lineView(line())}</Match>
                </Switch>
              </div>
            )}
          </Show>
        )}
      </For>
    </div>
  );
}
