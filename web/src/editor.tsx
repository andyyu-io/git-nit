import { createEffect, createMemo, createSignal, on } from "solid-js";
import { captureClass, highlightCode, type Highlights, type Run } from "./highlight";

/** The parts of a line its runs cut it into, with the classes of each part's capture. */
function lineNodes(line: string, runs: readonly Run[], names: readonly string[]): Node[] {
  const out: Node[] = [];
  let at = 0;
  for (const [s, e, capture] of runs) {
    const start = Math.min(s, line.length);
    const end = Math.min(e, line.length);
    if (start > at) out.push(document.createTextNode(line.slice(at, start)));
    if (end > start) {
      const span = document.createElement("span");
      span.className = captureClass(names[capture]!);
      span.textContent = line.slice(start, end);
      out.push(span);
    }
    at = Math.max(at, end);
  }
  if (at < line.length) out.push(document.createTextNode(line.slice(at)));
  return out;
}

/** The text as the box draws it behind the textarea. Highlights for an older
    text colour the lines they still reach until the new ones arrive. A last
    zero-width space keeps a trailing newline's empty line, which a pre
    otherwise doesn't draw. */
function drawn(text: string, h: Highlights | undefined): Node[] {
  const out: Node[] = [];
  text.split("\n").forEach((line, i) => {
    if (i > 0) out.push(document.createTextNode("\n"));
    out.push(...lineNodes(line, h?.lines[i] ?? [], h?.names ?? []));
  });
  out.push(document.createTextNode("\u{200b}"));
  return out;
}

/** A box to write markdown in: a textarea, which keeps the text, the caret and
    undo, with its text transparent over a pre that draws the same text
    highlighted. Colours only, so the two lay out the same. */
export function MarkdownEditor(props: {
  value: string;
  onInput: (text: string) => void;
  placeholder: string;
  /** Sizes the textarea: composer-text, reply-text or request-body. */
  class: string;
  classList?: Record<string, boolean>;
  /** On Cmd or Ctrl and Enter, where the box has a submit key. */
  submit?: () => void;
  ref?: (area: HTMLTextAreaElement) => void;
}) {
  let back!: HTMLPreElement;
  let area!: HTMLTextAreaElement;
  const [highlights, setHighlights] = createSignal<Highlights>();
  /** The latest request: only its answer is drawn. */
  let latest = 0;
  createEffect(
    on(
      () => props.value,
      (text) => {
        const id = ++latest;
        void highlightCode(text, "markdown").then((h) => {
          if (id === latest) setHighlights(h);
        });
      },
    ),
  );
  const nodes = createMemo(() => drawn(props.value, highlights()));
  const follow = () => {
    back.scrollTop = area.scrollTop;
  };
  createEffect(on(nodes, follow));
  return (
    <div class="editor">
      <pre ref={back} class="editor-text editor-back" aria-hidden="true">
        {nodes()}
      </pre>
      <textarea
        ref={(el) => {
          area = el;
          props.ref?.(el);
        }}
        class={`editor-text editor-input ${props.class}`}
        classList={props.classList}
        placeholder={props.placeholder}
        value={props.value}
        onInput={(e) => props.onInput(e.currentTarget.value)}
        onScroll={follow}
        onKeyDown={(e) => {
          if (props.submit && e.key === "Enter" && (e.metaKey || e.ctrlKey)) {
            e.preventDefault();
            props.submit();
          }
        }}
      />
    </div>
  );
}
