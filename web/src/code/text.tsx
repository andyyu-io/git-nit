import { createEffect, For, onCleanup } from "solid-js";
import type { Segment } from "./diffs";
import type { Highlights } from "../highlight/highlight";
import { DrawnLine } from "./drawn-line";
import type { Name, Spot } from "./names";
import { pieces, piecesOf, type Piece } from "./pieces";
import { hoveredOn, mark, markHovered, undrawn } from "./pointing";
import { linksIn, type Linked } from "./text-links";
import { TextLink } from "../ui/ui";
import "./text.css";

type MouseHandler = (e: MouseEvent & { currentTarget: HTMLElement }) => void;

/** The line a text is of, and what the pointer does over it. */
export type Pointing = { spot: () => Spot; move: MouseHandler; out: MouseHandler; click: MouseHandler };

function PieceView(props: { piece: Piece }) {
  const p = props.piece;
  const inner = p.class ? <span class={p.class}>{p.text}</span> : p.text;
  return p.changed ? <mark>{inner}</mark> : inner;
}

/** A line's text, coloured, with its changed words or a name in it marked. */
export function Text(props: {
  text: string;
  segments?: Segment[];
  highlights?: Highlights;
  line?: number;
  /** Without it, as where the text is itself in a link, it has no links either. */
  pointing?: Pointing;
  /** The name in it that a peek is open for. */
  open?: Name;
}) {
  let element!: HTMLSpanElement;
  const drawnStretches = () => {
    const cut: Linked[] = props.pointing
      ? linksIn(props.text, props.pointing.spot(), props.highlights)
      : [{ text: props.text, to: undefined }];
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
          return s.to ? <TextLink to={s.to}>{inner}</TextLink> : inner;
        }}
      </For>
    </span>
  );
}
