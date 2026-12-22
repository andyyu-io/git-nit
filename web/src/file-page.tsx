import { createEffect, createMemo, createResource, createSignal, For, on, onMount, Show } from "solid-js";
import { createWindowVirtualizer } from "@tanstack/solid-virtual";
import { A as Link, useLocation, useParams } from "@solidjs/router";
import type * as A from "./api";
import { blobText } from "./blobs";
import * as client from "./client";
import { splitLines } from "./diffs";
import { Text } from "./files";
import { shortOid } from "./format";
import { highlights } from "./highlight";
import * as links from "./links";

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
  return (
    <main class="page file-page">
      <Show when={file.error}>
        <p class="error">{String(file.error)}</p>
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
            </header>
            <Show when={!f.text.includes("\0")} fallback={<p class="muted">Binary file not shown.</p>}>
              <Lines file={f} />
            </Show>
          </>
        )}
      </Show>
    </main>
  );
}

const lineHeight = 24;

function Lines(props: { file: Loaded }) {
  const location = useLocation();
  const lines = createMemo(() => splitLines(props.file.text));
  const [colours] = createResource(() => props.file.version, highlights);
  const target = () => links.parseFileLine(location.hash);
  let list!: HTMLDivElement;
  const [margin, setMargin] = createSignal(0);
  const virtualizer = createWindowVirtualizer({
    get count() {
      return lines().length;
    },
    estimateSize: () => lineHeight,
    get scrollMargin() {
      return margin();
    },
    overscan: 30,
  });
  onMount(() => setMargin(list.getBoundingClientRect().top + window.scrollY));
  createEffect(
    on([target, margin], ([line]) => {
      if (line === undefined || line > lines().length) return;
      requestAnimationFrame(() => virtualizer.scrollToIndex(line - 1, { align: "center" }));
    }),
  );
  return (
    <div ref={list} class="file-lines" style={{ height: `${virtualizer.getTotalSize()}px` }}>
      <For each={virtualizer.getVirtualItems()}>
        {(item) => {
          const line = item.index + 1;
          return (
            <div
              ref={(el) => queueMicrotask(() => virtualizer.measureElement(el))}
              data-index={item.index}
              class="file-line"
              style={{ transform: `translateY(${item.start - margin()}px)` }}
            >
              <div class={target() === line ? "line line-target" : "line"}>
                <a class="no" href={links.fileLine(line)} bool:noscroll={true}>
                  {line}
                </a>
                <Text text={lines()[item.index]!} highlights={colours()} line={line} />
              </div>
            </div>
          );
        }}
      </For>
    </div>
  );
}
