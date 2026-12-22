import { createEffect, createResource, createSignal, For, on, onCleanup, onMount, Show } from "solid-js";
import { useLocation } from "@solidjs/router";
import type * as A from "./api";
import { blobText } from "./blobs";
import * as client from "./client";
import { splitLines } from "./diffs";
import { ApiError } from "./failure";
import { Text as LineText } from "./files";
import { highlights, type Highlights } from "./highlight";
import * as links from "./links";
import {
  lineOffset,
  nameAt,
  panelHeight,
  pieceAt,
  place,
  sections,
  unindented,
  type FileLines,
  type Placement,
  type Section,
} from "./names";

/** A line of a file at a commit, by number from 1. */
export type Spot = { commit: A.Oid; path: string; line: number };

/** Where a name is on the page, in px from the page's top left. */
type PagePlace = { left: number; top: number; bottom: number };

type Source = { version: A.FileVersion; lines: readonly string[] };

/** Reads a file at the commit asked about, once however many sections list it. */
type ReadSource = (path: string) => Promise<Source>;

type Answer = { kind: "found"; sections: Section[]; read: ReadSource } | { kind: "failed"; error: unknown };

type Panel = { at: PagePlace; commit: A.Oid; answer: Answer };

const [panel, setPanel] = createSignal<Panel>();

/** Counts the clicks on names and what closes the panel, so an answer that
    comes after a later one is dropped. */
let turn = 0;

function close() {
  turn++;
  setPanel(undefined);
}

/** Closes the panel once a click in it has been handled: a link to the line the
    page already names doesn't navigate. */
const closeAfter = () => void setTimeout(close);

type Caret = { node: Node; offset: number };

function caretAt(x: number, y: number): Caret | undefined {
  const position = document.caretPositionFromPoint?.(x, y);
  if (position) return { node: position.offsetNode, offset: position.offset };
  const range = document.caretRangeFromPoint?.(x, y);
  return range ? { node: range.startContainer, offset: range.startOffset } : undefined;
}

/** A line as it is drawn: the text nodes in its element. */
class DrawnLine {
  readonly nodes: Text[] = [];
  readonly pieces: string[];
  constructor(element: HTMLElement) {
    const walker = document.createTreeWalker(element, NodeFilter.SHOW_TEXT);
    while (walker.nextNode()) this.nodes.push(walker.currentNode as Text);
    this.pieces = this.nodes.map((n) => n.data);
  }

  /** Where characters are drawn, the first row of them if they wrap. */
  rect(start: number, end: number): DOMRect | undefined {
    const from = pieceAt(this.pieces, start);
    const last = pieceAt(this.pieces, end - 1);
    const range = document.createRange();
    range.setStart(this.nodes[from.piece]!, from.offset);
    range.setEnd(this.nodes[last.piece]!, last.offset + 1);
    return range.getClientRects()[0];
  }

  /** The character drawn at a point, which the caret nearest it is before or after. */
  characterAt(x: number, y: number): number | undefined {
    const caret = caretAt(x, y);
    const piece = caret ? this.nodes.indexOf(caret.node as Text) : -1;
    if (!caret || piece < 0) return undefined;
    const after = lineOffset(this.pieces, { piece, offset: caret.offset });
    const length = this.pieces.join("").length;
    return [after, after - 1].find((i) => {
      const r = i >= 0 && i < length ? this.rect(i, i + 1) : undefined;
      return r && r.left <= x && x <= r.right;
    });
  }
}

const isPlainClick = (e: MouseEvent) => !(e.metaKey || e.ctrlKey || e.shiftKey || e.altKey);

const notIndexed = (e: unknown) => e instanceof ApiError && e.code === "commit_not_indexed";

function reader(commit: A.Oid): ReadSource {
  const sources = new Map<string, Promise<Source>>();
  const read = async (path: string): Promise<Source> => {
    const version = await client.file(commit, path);
    return { version, lines: splitLines(await blobText(version.blob)) };
  };
  return (path) => {
    const source = sources.get(path) ?? read(path);
    sources.set(path, source);
    return source;
  };
}

/** What to show of a name; undefined if there is nothing, or no index to say. */
async function ask(spot: Spot, character: number): Promise<Answer | undefined> {
  const locate = (query: client.SymbolQuery) =>
    client.locate(spot.commit, query, spot.path, { line: spot.line - 1, character });
  try {
    const [definition, declaration, implementation, references] = await Promise.all([
      locate("definition"),
      locate("declaration"),
      locate("implementation"),
      locate("references"),
    ]);
    const found = sections({ definition, declaration, implementation, references });
    return found.length === 0 ? undefined : { kind: "found", sections: found, read: reader(spot.commit) };
  } catch (error) {
    return notIndexed(error) ? undefined : { kind: "failed", error };
  }
}

/** Opens the panel for the name clicked in a line's text, unless the click
    selected text or isn't on a name. */
export async function showName(e: MouseEvent & { currentTarget: HTMLElement }, spot: Spot): Promise<void> {
  if (!isPlainClick(e) || getSelection()?.isCollapsed === false) return;
  const line = new DrawnLine(e.currentTarget);
  const character = line.characterAt(e.clientX, e.clientY);
  const name = character === undefined ? undefined : nameAt(line.pieces.join(""), character);
  const rect = name && line.rect(name.start, name.end);
  if (character === undefined || !rect) return;
  const at = {
    left: rect.left + window.scrollX,
    top: rect.top + window.scrollY,
    bottom: rect.bottom + window.scrollY,
  };
  const mine = ++turn;
  const answer = await ask(spot, character);
  if (mine === turn) setPanel(answer && { at, commit: spot.commit, answer });
}

/** Shows where the name last clicked is defined and used. */
export function NamesPanel() {
  const location = useLocation();
  createEffect(on(() => [location.pathname, location.search, location.hash], close, { defer: true }));
  let element: HTMLDivElement | undefined;
  const onPointerDown = (e: PointerEvent) => {
    if (!(e.target instanceof Node && element?.contains(e.target))) close();
  };
  /** Before the keymap, which leaves a key alone once it is handled. */
  const onKeyDown = (e: KeyboardEvent) => {
    if (e.key !== "Escape" || !panel()) return;
    e.preventDefault();
    close();
  };
  onMount(() => {
    window.addEventListener("pointerdown", onPointerDown, { capture: true });
    window.addEventListener("keydown", onKeyDown, { capture: true });
    onCleanup(() => {
      window.removeEventListener("pointerdown", onPointerDown, { capture: true });
      window.removeEventListener("keydown", onKeyDown, { capture: true });
    });
  });
  return (
    <Show when={panel()} keyed>
      {(p) => <Placed panel={p} ref={(el) => (element = el)} />}
    </Show>
  );
}

function Placed(props: { panel: Panel; ref: (el: HTMLDivElement) => void }) {
  const at = props.panel.at;
  let element!: HTMLDivElement;
  const [placement, setPlacement] = createSignal<Placement>({ side: "below", maxHeight: panelHeight });
  const [left, setLeft] = createSignal(at.left);
  onMount(() => {
    const name = { top: at.top - window.scrollY, bottom: at.bottom - window.scrollY };
    setPlacement(place(name, element.offsetHeight, window.innerHeight));
    const right = window.scrollX + document.documentElement.clientWidth - 8;
    setLeft(Math.max(8, Math.min(at.left, right - element.offsetWidth)));
  });
  const top = () => {
    switch (placement().side) {
      case "below":
        return { top: `${at.bottom + 4}px` };
      case "above":
        return { top: `${at.top - 4}px`, transform: "translateY(-100%)" };
    }
  };
  return (
    <div
      ref={(el) => {
        element = el;
        props.ref(el);
      }}
      class="names-panel"
      style={{ left: `${left()}px`, "max-height": `${placement().maxHeight}px`, ...top() }}
    >
      <AnswerView commit={props.panel.commit} answer={props.panel.answer} />
    </div>
  );
}

function AnswerView(props: { commit: A.Oid; answer: Answer }) {
  const answer = props.answer;
  switch (answer.kind) {
    case "failed":
      return <p class="error">{String(answer.error)}</p>;
    case "found":
      return (
        <For each={answer.sections}>
          {(section) => (
            <section>
              <h3>{section.title}</h3>
              <For each={section.files}>
                {(file) => <FileLinesView commit={props.commit} file={file} read={answer.read} />}
              </For>
            </section>
          )}
        </For>
      );
  }
}

function FileLinesView(props: { commit: A.Oid; file: FileLines; read: ReadSource }) {
  const [source] = createResource(
    () => props.file,
    async ({ path, lines }) => {
      const read = await props.read(path);
      const beyond = lines.find((n) => n > read.lines.length);
      if (beyond !== undefined) throw new Error(`${path} has no line ${beyond}`);
      return read;
    },
  );
  const [colours] = createResource(() => (source.error ? undefined : source()?.version), highlights);
  return (
    <>
      <div class="names-path">{props.file.path}</div>
      <Show when={source.error}>
        <p class="error">{String(source.error)}</p>
      </Show>
      <For each={props.file.lines}>
        {(line) => (
          <a
            class="names-line"
            href={links.file(props.commit, props.file.path, line)}
            bool:noscroll={true}
            onClick={(e) => isPlainClick(e) && closeAfter()}
          >
            <span class="no">{line}</span>
            <Show when={!source.error && source()} fallback={<span class="text" />}>
              {(s) => <SourceLine source={s()} line={line} colours={colours()} />}
            </Show>
          </a>
        )}
      </For>
    </>
  );
}

function SourceLine(props: { source: Source; line: number; colours?: Highlights }) {
  const drawn = () => unindented(props.source.lines[props.line - 1]!, props.colours?.lines[props.line - 1] ?? []);
  const colours = (): Highlights => ({ names: props.colours?.names ?? [], lines: [drawn().runs] });
  return <LineText text={drawn().text} highlights={colours()} line={1} />;
}
