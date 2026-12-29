import { createEffect, For, onCleanup } from "solid-js";
import type { Segment } from "./diffs";
import type { Highlights } from "../highlight/highlight";
import { DrawnLine } from "./drawn-line";
import type { Name, Spot } from "./names";
import { pieces, piecesOf, type Piece } from "./pieces";
import { hoveredOn, mark, markHovered, undrawn } from "./pointing";
import { stretches, type Stretch } from "../lib/urls";
import { UrlLink } from "../ui/ui";
import "./text.css";

type MouseHandler = (e: MouseEvent & { currentTarget: HTMLElement }) => void;

/** The line a text is of, and what the pointer does over it. */
export type Pointing = { spot: () => Spot; move: MouseHandler; out: MouseHandler; click: MouseHandler };

/** Whether the URLs in a text are links: "plain" where the text is itself in a link. */
type Urls = "linked" | "plain";

function stretchesOf(text: string, urls: Urls): Stretch[] {
  switch (urls) {
    case "linked":
      return stretches(text);
    case "plain":
      return [{ text, isUrl: false }];
  }
}

function PieceView(props: { piece: Piece }) {
  const p = props.piece;
  const inner = p.class ? <span class={p.class}>{p.text}</span> : p.text;
  return p.changed ? <mark>{inner}</mark> : inner;
}

/** A line's text, coloured, with its changed words or a name in it marked. */
export function Text(props: {
  text: string;
  urls: Urls;
  segments?: Segment[];
  highlights?: Highlights;
  line?: number;
  pointing?: Pointing;
  /** The name in it that a peek is open for. */
  open?: Name;
}) {
  let element!: HTMLSpanElement;
  const drawnStretches = () => {
    const cut = stretchesOf(props.text, props.urls);
    const line = pieces(props.text, runs(), props.highlights?.names ?? [], props.segments);
    const inside = piecesOf(cut.map((s) => s.text), line);
    return cut.map((s, i) => ({ ...s, pieces: inside[i]! }));
  };
  const runs = () => (props.highlights && props.line !== undefined ? props.highlights.lines[props.line - 1] : undefined);
  /** Read again whenever the text is drawn anew, as marks are on its nodes. */
  const drawn = () => {
    props.text;
    runs();
    props.segments;
    return new DrawnLine(element);
  };
  createEffect(() => {
    if (props.open) mark("name-open", drawn().range(props.open));
  });
  createEffect(() => {
    const names = props.pointing ? hoveredOn(props.pointing.spot()) : [];
    if (names.length === 0) return;
    const line = drawn();
    onCleanup(markHovered(names.map((name) => line.range(name))));
  });
  onCleanup(() => undrawn(element));
  return (
    <span
      ref={element}
      class="text"
      onClick={(e) => props.pointing?.click(e)}
      onMouseMove={(e) => props.pointing?.move(e)}
      onMouseOut={(e) => props.pointing?.out(e)}
    >
      <For each={drawnStretches()}>
        {(s) => {
          const inner = <For each={s.pieces}>{(p) => <PieceView piece={p} />}</For>;
          return s.isUrl ? <UrlLink url={s.text}>{inner}</UrlLink> : inner;
        }}
      </For>
    </span>
  );
}
