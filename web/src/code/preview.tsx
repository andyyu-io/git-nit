import { createEffect, createMemo, createSignal, For, on, onMount } from "solid-js";
import { onResize } from "../lib/listen";
import { markNames } from "./excerpt";
import { linesIn } from "./peek-layout";
import type { Entry } from "./found";
import type { Spot } from "./names";
import { pointing, type Pointed } from "./pointing";
import type { Source } from "./sources";
import { Text } from "./text";
import { columns } from "./wrap";

/** As .preview-line is tall in preview.css, in px. */
const lineHeight = 20;

type Scroll = { top: number; left: number };

/** A file around one of its lines, which scrolls. */
export function Preview(props: {
  spot: Spot;
  entry: Entry;
  source: Extract<Source, { kind: "read" }>;
  /** Where it was scrolled to when last drawn, if that is of the same entry. */
  scrolled: Scroll | undefined;
  onScroll: (to: Scroll) => void;
  onClickName: (e: MouseEvent, at: Pointed) => void;
}) {
  let box!: HTMLDivElement;
  const [view, setView] = createSignal({ top: 0, height: 0 }, { equals: (a, b) => a.top === b.top && a.height === b.height });
  const count = () => props.source.lines.length;
  const read = () => setView({ top: box.scrollTop, height: box.clientHeight });
  const lines = createMemo(() => {
    const { first, end } = linesIn(view(), lineHeight, count(), 10);
    return Array.from({ length: end - first }, (_, i) => first + i + 1);
  });
  const fileLines = createMemo(() => props.source.lines);
  const width = createMemo(() => fileLines().reduce((most, l) => Math.max(most, columns(l)), 0));
  const digits = () => String(count()).length;
  const scrollTo = ({ top, left }: Scroll) => {
    box.scrollTop = top;
    box.scrollLeft = left;
    read();
  };
  /** Puts the entry in the middle, and its name in sight if that is far along the line. */
  const centre = () => {
    const above = Math.floor((box.clientHeight / lineHeight - 1) / 2);
    scrollTo({ top: (props.spot.line - 1 - above) * lineHeight, left: 0 });
    const name = box.querySelector(".preview-at mark")?.getBoundingClientRect();
    const right = box.getBoundingClientRect().right;
    if (name && name.right > right - 24) box.scrollLeft = name.left - right + box.clientWidth / 2;
  };
  onMount(() => {
    if (props.scrolled) scrollTo(props.scrolled);
    else centre();
    onResize(box, read);
  });
  createEffect(on(() => [props.entry, fileLines()], centre, { defer: true }));
  return (
    <div
      ref={box}
      class="preview"
      onScroll={() => {
        read();
        props.onScroll({ top: box.scrollTop, left: box.scrollLeft });
      }}
    >
      <div
        class="preview-lines"
        style={{
          height: `${count() * lineHeight}px`,
          "--preview-digits": digits(),
          "--preview-columns": width(),
        }}
      >
        <For each={lines()}>
          {(line) => {
            const isEntry = () => line === props.spot.line;
            const text = () => fileLines()[line - 1] ?? "";
            return (
              <div
                class={isEntry() ? "preview-line preview-at" : "preview-line"}
                style={{ top: `${(line - 1) * lineHeight}px` }}
              >
                <span class="no">{line}</span>
                <Text
                  text={text()}
                  urls="linked"
                  segments={isEntry() ? markNames(text(), props.entry.names) : undefined}
                  highlights={props.source.colours}
                  line={line}
                  pointing={pointing(() => ({ ...props.spot, line }), props.onClickName)}
                />
              </div>
            );
          }}
        </For>
      </div>
    </div>
  );
}
