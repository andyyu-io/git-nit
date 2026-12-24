import { createEffect, createMemo, on, onCleanup, onMount, Show } from "solid-js";
import { readNames } from "./file-names";
import { BackIcon, CloseIcon } from "../ui/icons";
import * as links from "../lib/links";
import type { Answer } from "./look-up";
import { listed, moveTo, splitPath, type Entry, type Listed } from "./found";
import { peekHeight, scrollIntoList } from "./peek-layout";
import type { Spot } from "./names";
import { isPlain, NamesList } from "./names-list";
import type { Look, Peek } from "./peek";
import { Preview } from "./preview";
import type { Source } from "./sources";
import { Message } from "../ui/ui";

type Found = Extract<Answer, { kind: "found" }>;

/** Whether an element can scroll the way a wheel turns. */
function scrolls(el: Element, e: WheelEvent): boolean {
  if (Math.abs(e.deltaX) > Math.abs(e.deltaY)) return el.scrollWidth > el.clientWidth;
  return e.deltaY < 0 ? el.scrollTop > 0 : el.scrollTop + el.clientHeight < el.scrollHeight - 1;
}

/** Keeps the wheel from scrolling the page once what is under the pointer is at its end. */
function onWheel(e: WheelEvent) {
  const box = e.target instanceof Element ? e.target.closest(".preview, .names-list") : null;
  if (!e.ctrlKey && !(box && scrolls(box, e))) e.preventDefault();
}

/** Where a name is defined and used, in a row under its line. */
export function PeekView(props: { peek: Peek }) {
  const peek = props.peek;
  let root!: HTMLElement;
  let keys: (e: KeyboardEvent) => void = () => {};
  const isInView = () => {
    const { top, bottom } = root.getBoundingClientRect();
    return bottom > 0 && top < window.innerHeight;
  };
  /** Keys pressed in it are its own, not the page's, unless it has been scrolled out of sight. */
  const onKeyDown = (e: KeyboardEvent) => {
    if (e.key === "Escape" && isPlain(e)) {
      e.preventDefault();
      e.stopPropagation();
      peek.close();
      return;
    }
    if (isInView()) {
      e.stopPropagation();
      if (isPlain(e)) keys(e);
    } else if (document.activeElement instanceof HTMLElement) document.activeElement.blur();
  };
  onMount(() => {
    root.addEventListener("keydown", onKeyDown);
    root.addEventListener("wheel", onWheel, { passive: false });
  });
  onCleanup(() => peek.undraw(root.contains(document.activeElement) ? "focused" : "not focused"));
  return (
    <section
      ref={root}
      class="peek"
      tabindex={-1}
      style={{ height: `${peekHeight}px` }}
      aria-label={`Where ${peek.look()?.at.text} is defined and used`}
    >
      <Show when={peek.look()} keyed>
        {(look) => <LookView peek={peek} look={look} root={root} onKeys={(handle) => (keys = handle)} />}
      </Show>
    </section>
  );
}

function found(answer: Answer | undefined): Found | undefined {
  switch (answer?.kind) {
    case "found":
      return answer;
    case "failed":
    case undefined:
      return undefined;
  }
}

/** Why there is nothing to list, once that is known. */
function nothing(answer: Answer | undefined): { error: string } | { note: string } | undefined {
  switch (answer?.kind) {
    case "failed":
      return { error: String(answer.error) };
    case "found":
      return answer.sections.length === 0 ? { note: "The index has nothing on this name." } : undefined;
    case undefined:
      return undefined;
  }
}

function LookView(props: {
  peek: Peek;
  look: Look;
  root: HTMLElement;
  /** Given what to do with keys pressed without a modifier. */
  onKeys: (handle: (e: KeyboardEvent) => void) => void;
}) {
  const { peek, look, root } = props;
  let list: HTMLDivElement | undefined;
  const answer = () => found(look.answer());
  const entries = createMemo((): Listed[] => listed(answer()?.sections ?? []));
  const at = () => Math.min(look.selected(), entries().length - 1);
  const selected = createMemo(() => entries()[at()]);
  const spot = (): Spot | undefined => {
    const s = selected();
    return s && { commit: look.at.spot.commit, path: s.path, line: s.entry.line };
  };
  const selectedElement = () => list?.querySelector<HTMLElement>(".names-selected") ?? undefined;
  const select = (index: number) => {
    if (index !== at()) look.scrolled.preview = undefined;
    look.select(index);
    const el = selectedElement();
    if (!list || !el) return;
    el.focus({ preventScroll: true });
    const { top, bottom } = list.getBoundingClientRect();
    const headings = parseFloat(getComputedStyle(list).scrollPaddingTop);
    list.scrollTop += scrollIntoList(el.getBoundingClientRect(), { top: top + headings, bottom });
  };
  props.onKeys((e) => {
    const to = moveTo(e.key, at(), entries().length);
    if (to !== undefined) {
      e.preventDefault();
      select(to);
    } else if (e.key === "Backspace" && peek.previous()) {
      e.preventDefault();
      peek.back();
    } else if (e.key === "Enter" && !(e.target instanceof Element && e.target.closest(".peek-head"))) {
      e.preventDefault();
      const s = spot();
      if (s) peek.follow(s);
    }
  });
  createEffect(
    on(look.answer, () => {
      if (list && look.scrolled.list !== undefined) list.scrollTop = look.scrolled.list;
      if (!peek.wantsFocus() && document.activeElement !== root) return;
      (selectedElement() ?? root).focus({ preventScroll: true });
      if (list && root.contains(document.activeElement)) peek.focused();
    }),
  );
  createEffect(() => {
    const s = spot();
    if (!s) return;
    void answer()?.sources.read(s.path);
    void readNames(s.commit, s.path);
  });
  return (
    <>
      <Head peek={peek} look={look} spot={spot()} />
      <Show when={nothing(look.answer())} keyed>
        {(why) => ("error" in why ? <p class="error peek-nothing"><Message text={why.error} /></p> : <p class="muted peek-nothing">{why.note}</p>)}
      </Show>
      <Show when={selected() && answer()} keyed>
        {(a) => (
          <div class="peek-body">
            <div class="peek-preview">
              <PreviewOf peek={peek} look={look} spot={spot()!} entry={selected()!.entry} source={a.sources.get(selected()!.path)} />
            </div>
            <NamesList
              ref={(el) => (list = el)}
              sections={a.sections}
              sources={a.sources}
              from={look.at.spot}
              page={peek.page()}
              selected={selected()?.entry}
              onSelect={(entry) => select(entries().findIndex((l) => l.entry === entry))}
              onFollow={peek.follow}
              onScroll={(top) => (look.scrolled.list = top)}
            />
          </div>
        )}
      </Show>
    </>
  );
}

function Head(props: { peek: Peek; look: Look; spot: Spot | undefined }) {
  return (
    <header class="peek-head">
      <Show when={props.peek.previous()}>
        {(previous) => (
          <button
            class="icon-button"
            title={`Back to ${previous().at.text} (Backspace)`}
            aria-label={`Back to ${previous().at.text}`}
            onClick={props.peek.back}
          >
            <BackIcon />
          </button>
        )}
      </Show>
      <Show when={props.spot} fallback={<span class="peek-file" />}>
        {(spot) => {
          const path = () => splitPath(spot().path);
          return (
            <a
              class="peek-file"
              href={links.file(spot().commit, spot().path, spot().line)}
              bool:noscroll={true}
              title={`Open ${spot().path}`}
            >
              <span class="names-file-name">{path().name}</span>
              <span class="names-file-dir">{path().dir}</span>
            </a>
          );
        }}
      </Show>
      <code class="peek-name">{props.look.at.text}</code>
      <button class="icon-button" title="Close (Esc)" aria-label="Close" onClick={props.peek.close}>
        <CloseIcon />
      </button>
    </header>
  );
}

function read(source: Source | undefined): Extract<Source, { kind: "read" }> | undefined {
  switch (source?.kind) {
    case "read":
      return source;
    case "failed":
    case undefined:
      return undefined;
  }
}

function PreviewOf(props: { peek: Peek; look: Look; spot: Spot; entry: Entry; source: Source | undefined }) {
  return (
    <Show when={read(props.source)}>
      {(source) => (
        <Preview
          spot={props.spot}
          entry={props.entry}
          source={source()}
          scrolled={props.look.scrolled.preview}
          onScroll={(to) => (props.look.scrolled.preview = to)}
          onClickName={props.peek.clickInside}
        />
      )}
    </Show>
  );
}
