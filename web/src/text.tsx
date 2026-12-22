import { For, Show } from "solid-js";
import type { Segment } from "./diffs";
import type { Highlights } from "./highlight";
import { pieces } from "./pieces";

/** A line's text, coloured, with its changed words or a name in it marked. */
export function Text(props: {
  text: string;
  segments?: Segment[];
  highlights?: Highlights;
  line?: number;
  onClick?: (e: MouseEvent & { currentTarget: HTMLElement }) => void;
}) {
  const runs = () => (props.highlights && props.line !== undefined ? props.highlights.lines[props.line - 1] : undefined);
  return (
    <span class="text" onClick={(e) => props.onClick?.(e)}>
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
