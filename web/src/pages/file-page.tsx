import {
  createEffect,
  createMemo,
  createResource,
  For,
  Match,
  on,
  Show,
  Switch,
} from "solid-js";
import { A as Link, useLocation, useNavigate, useParams, useSearchParams } from "@solidjs/router";
import type * as A from "../api";
import { blobText } from "../lib/blobs";
import * as client from "../lib/client";
import { splitLines } from "../code/diffs";
import { createFlash } from "../lib/flash";
import { readNames } from "../code/file-names";
import { bringIntoView } from "../ui/bring-into-view";
import { highlights } from "../highlight/highlight";
import { decoded } from "../lib/destination";
import { isMarkdown } from "../lib/filetype";
import * as links from "../lib/links";
import { followIndex, isIndexed } from "../code/index-follower";
import { IndexMark } from "../code/index-mark";
import { Markdown } from "../code/markdown";
import { idPrefix } from "../code/safe-html";
import type { CodePage } from "../code/look-up";
import { peekHeight, withAfter } from "../code/peek-layout";
import { createPeek } from "../code/peek";
import { PeekView } from "../code/peek-view";
import { pointing } from "../code/pointing";
import { createRowVirtualizer } from "../ui/row-virtualizer";
import { useScrollMemory } from "../ui/scroll-memory";
import { useTextScroll } from "../ui/text-scroll";
import { Text } from "../code/text";
import { CopyableCommit, CopyButton, LoadError } from "../ui/ui";
import { fileView, type FileView } from "./file-view";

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
  const location = useLocation();
  const [search] = useSearchParams();
  const index = followIndex(() => params.oid!, "view");
  createEffect(() => {
    const f = file.error ? undefined : file();
    if (f && isIndexed(index(), params.oid!)) void readNames(params.oid!, f.version.path);
  });
  return (
    <main class="page file-page">
      <LoadError error={file.error} />
      <Show when={!file.error && file()} keyed>
        {(f) => (
          <>
            <header class="file-page-header">
              <code>{f.version.path}</code>
              <CopyButton text={f.version.path} title="Copy the path" />
              <span class="muted">
                at{" "}
                <CopyableCommit oid={params.oid!} />
              </span>
              <IndexMark heard={index()} />
              <Show when={isMarkdown(f.version.path)}>
                <ViewSwitch view={fileView(f.version.path, location.hash, search.view)} />
              </Show>
            </header>
            <Show when={!f.text.includes("\0")} fallback={<p class="muted">Binary file not shown.</p>}>
              <Show
                when={fileView(f.version.path, location.hash, search.view) === "rendered"}
                fallback={<Lines commit={params.oid!} file={f} />}
              >
                <Rendered commit={params.oid!} file={f} />
              </Show>
            </Show>
          </>
        )}
      </Show>
    </main>
  );
}

function Rendered(props: { commit: A.Oid; file: Loaded }) {
  let element!: HTMLDivElement;
  useTextScroll({
    element: () => element,
    named: (hash) => {
      const name = decoded(hash.slice(1));
      if (!name) return undefined;
      const id = CSS.escape(idPrefix + name);
      return element.querySelector(`#${id}, [name="${id}"]`) ?? undefined;
    },
  });
  return (
    <div ref={element} class="file-rendered">
      <Markdown source={props.file.text} from={{ commit: props.commit, path: props.file.version.path }} />
    </div>
  );
}

function ViewSwitch(props: { view: FileView }) {
  const location = useLocation();
  const href = (v: FileView) => {
    switch (v) {
      case "rendered":
        return links.withParam(location, "view", undefined);
      case "source":
        return links.withParam(location, "view", "source");
    }
  };
  const option = (v: FileView, label: string) => (
    <Link href={href(v)} class={props.view === v ? "segment segment-active" : "segment"}>
      {label}
    </Link>
  );
  return (
    <span class="segmented">
      {option("rendered", "Rendered")}
      {option("source", "Source")}
    </span>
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
  const { virtualizer, margin } = createRowVirtualizer({
    rows,
    keyOf: (row) => row,
    height: (row) => (row === "peek" ? peekHeight : lineHeight),
    list: () => list,
  });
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
    on(target, (line) => {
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
