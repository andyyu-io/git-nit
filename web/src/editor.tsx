import { createEffect, createMemo, createSignal, on } from "solid-js";
import { continueList, linkOnPaste, wrap, type Edit, type Selected } from "./editing";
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

/** The edit a key makes, if it's one of the box's own: Cmd or Ctrl and B or
    I make the selection strong or emphasized, and Enter continues a list. */
function keyEdit(e: KeyboardEvent, s: Selected): Edit | undefined {
  const command = (e.metaKey || e.ctrlKey) && !e.altKey && !e.shiftKey;
  const plain = !e.metaKey && !e.ctrlKey && !e.altKey && !e.shiftKey;
  if (command && e.key.toLowerCase() === "b") return wrap(s, "**");
  if (command && e.key.toLowerCase() === "i") return wrap(s, "_");
  if (plain && e.key === "Enter") return continueList(s);
  return undefined;
}

/** Makes an edit as typing would, through execCommand, so that undo undoes
    it; where execCommand can't, by setting the text, which undo then skips. */
function apply(area: HTMLTextAreaElement, e: Edit): void {
  area.setSelectionRange(e.from, e.to);
  const done = e.insert === "" ? document.execCommand("delete") : document.execCommand("insertText", false, e.insert);
  if (!done) {
    area.setRangeText(e.insert, e.from, e.to);
    area.dispatchEvent(new Event("input", { bubbles: true }));
  }
  area.setSelectionRange(e.select.start, e.select.end);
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
  const selected = (): Selected => ({ text: area.value, start: area.selectionStart, end: area.selectionEnd });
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
          if (e.isComposing) return;
          if (props.submit && e.key === "Enter" && (e.metaKey || e.ctrlKey)) {
            e.preventDefault();
            props.submit();
            return;
          }
          const edit = keyEdit(e, selected());
          if (!edit) return;
          e.preventDefault();
          apply(area, edit);
        }}
        onPaste={(e) => {
          const edit = linkOnPaste(selected(), e.clipboardData?.getData("text/plain") ?? "");
          if (!edit) return;
          e.preventDefault();
          apply(area, edit);
        }}
      />
    </div>
  );
}
