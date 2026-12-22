import { For, Show } from "solid-js";
import type { Segment } from "./diffs";
import type { Highlights } from "./highlight";
import { pieces } from "./pieces";

type MouseHandler = (e: MouseEvent & { currentTarget: HTMLElement }) => void;

/** What the pointer does over a line's text. */
export type Pointing = { move: MouseHandler; out: MouseHandler; click: MouseHandler };

/** A line's text, coloured, with its changed words or a name in it marked. */
export function Text(props: {
  text: string;
  segments?: Segment[];
  highlights?: Highlights;
  line?: number;
  pointing?: Pointing;
}) {
  const runs = () => (props.highlights && props.line !== undefined ? props.highlights.lines[props.line - 1] : undefined);
  return (
    <span
      class="text"
      onClick={(e) => props.pointing?.click(e)}
      onMouseMove={(e) => props.pointing?.move(e)}
      onMouseOut={(e) => props.pointing?.out(e)}
    >
      <Show when={runs() || props.segments} fallback={props.text}>
        <For each={pieces(props.text, runs(), props.highlights?.names ?? [], props.segments)}>
          {(p) => {
            const inner = p.class ? <span class={p.class}>{p.text}</span> : p.text;
            return p.changed ? <mark>{inner}</mark> : inner;
          }}
        </For>
      </Show>
    </span>
  );
}
