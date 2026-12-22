import { For, onCleanup, onMount, Show } from "solid-js";
import { JumpIcon } from "./icons";
import * as links from "./links";
import { follow, type Answer, type CodePage } from "./look-up";
import { excerpt, splitPath, type Entry, type FileEntries, type Section, type SectionKind, type Spot } from "./names";
import type { Source, Sources } from "./sources";
import { Text } from "./text";

const titles: Record<SectionKind, string> = {
  definition: "Definition",
  declaration: "Declaration",
  implementation: "Implementations",
  references: "References",
};

const isPlain = (e: MouseEvent | KeyboardEvent) => !(e.metaKey || e.ctrlKey || e.shiftKey || e.altKey);

type ListProps = {
  /** The name looked up. */
  from: Spot;
  page: CodePage;
  /** An entry is about to be followed. */
  onFollow: () => void;
};

/** Where a name is defined and used, by file. Fills whatever box it is in,
    which scrolls. Once focused, the arrow keys move through the entries. */
export function NamesList(props: ListProps & { answer: Answer; ref: (el: HTMLDivElement) => void }) {
  let list!: HTMLDivElement;
  const onKeyDown = (e: KeyboardEvent) => {
    const to = isPlain(e) ? entryFor(e.key, [...list.querySelectorAll<HTMLElement>(".names-line")]) : undefined;
    if (!to) return;
    e.preventDefault();
    to.focus();
  };
  return (
    <div
      ref={(el) => {
        list = el;
        props.ref(el);
      }}
      class="names-list"
      tabindex={-1}
      onKeyDown={onKeyDown}
    >
      <AnswerView {...props} />
    </div>
  );
}

/** The entry a key moves to from the one that has the focus. */
function entryFor(key: string, entries: readonly HTMLElement[]): HTMLElement | undefined {
  const at = entries.findIndex((el) => el === document.activeElement);
  switch (key) {
    case "ArrowDown":
      return entries[Math.min(at + 1, entries.length - 1)];
    case "ArrowUp":
      return entries[Math.max(at - 1, 0)];
    case "Home":
      return entries[0];
    case "End":
      return entries[entries.length - 1];
    default:
      return undefined;
  }
}

function AnswerView(props: ListProps & { answer: Answer }) {
  const answer = props.answer;
  switch (answer.kind) {
    case "failed":
      return <p class="error">{String(answer.error)}</p>;
    case "found":
      return (
        <For each={answer.sections}>
          {(section) => <SectionView {...props} section={section} sources={answer.sources} />}
        </For>
      );
  }
}

function SectionView(props: ListProps & { section: Section; sources: Sources }) {
  return (
    <section class="names-section">
      <h3>
        {titles[props.section.kind]} <span class="counter">{props.section.count}</span>
      </h3>
      <For each={props.section.files}>{(file) => <FileView {...props} file={file} />}</For>
    </section>
  );
}

/** Calls `seen` when an element is about to be scrolled into view. */
function whenNear(element: () => HTMLElement, seen: () => void) {
  onMount(() => {
    const observer = new IntersectionObserver(
      (entries) => {
        if (!entries.some((e) => e.isIntersecting)) return;
        observer.disconnect();
        seen();
      },
      { rootMargin: "400px" },
    );
    observer.observe(element());
    onCleanup(() => observer.disconnect());
  });
}

function FileView(props: ListProps & { file: FileEntries; sources: Sources }) {
  let element!: HTMLDivElement;
  whenNear(
    () => element,
    () => void props.sources.read(props.file.path),
  );
  const source = () => props.sources.get(props.file.path);
  const path = splitPath(props.file.path);
  return (
    <div ref={element} class="names-file">
      <h4 title={props.file.path}>
        <span class="names-file-name">{path.name}</span>
        <span class="names-file-dir">{path.dir}</span>
        <span class="counter">{props.file.count}</span>
      </h4>
      <Show when={failure(source())}>{(e) => <p class="error">{e()}</p>}</Show>
      <For each={props.file.entries}>{(entry) => <EntryView {...props} entry={entry} source={source()} />}</For>
    </div>
  );
}

function failure(source: Source | undefined): string | undefined {
  switch (source?.kind) {
    case "failed":
      return String(source.error);
    case "read":
    case undefined:
      return undefined;
  }
}

function EntryView(props: ListProps & { file: FileEntries; entry: Entry; source: Source | undefined }) {
  const to: Spot = { commit: props.from.commit, path: props.file.path, line: props.entry.line };
  const stays = props.page.jump(to) !== undefined;
  const isHere = to.path === props.from.path && to.line === props.from.line;
  const onClick = (e: MouseEvent) => {
    if (!isPlain(e)) return;
    e.preventDefault();
    props.onFollow();
    follow(props.page, to);
  };
  return (
    <a
      class={isHere ? "names-line names-here" : "names-line"}
      href={links.file(to.commit, to.path, to.line)}
      aria-current={isHere ? "location" : undefined}
      onClick={onClick}
    >
      <span class="no">{to.line}</span>
      <EntryText entry={props.entry} source={props.source} />
      <Show when={isHere}>
        <span class="names-tag">here</span>
      </Show>
      <Show when={stays && !isHere}>
        <span class="names-tag" title="On this page">
          <JumpIcon />
          <span class="visually-hidden">on this page</span>
        </span>
      </Show>
    </a>
  );
}

function EntryText(props: { entry: Entry; source: Source | undefined }) {
  const shown = () => {
    const source = props.source;
    switch (source?.kind) {
      case "read":
        return excerptOf(source, props.entry);
      case "failed":
      case undefined:
        return undefined;
    }
  };
  return (
    <Show when={shown()} fallback={<span class="text" />}>
      {(s) => (
        <Text
          text={s().text}
          segments={s().segments}
          highlights={{ names: s().captures, lines: [s().runs] }}
          line={1}
        />
      )}
    </Show>
  );
}

function excerptOf({ lines, colours }: Extract<Source, { kind: "read" }>, { line, names }: Entry) {
  const text = lines[line - 1];
  if (text === undefined) throw new Error(`the index has line ${line} of a file of ${lines.length}`);
  return { ...excerpt(text, colours?.lines[line - 1] ?? [], names), captures: colours?.names ?? [] };
}
