import { createMemo, For, type JSX } from "solid-js";

/** Draws a list's items by key: one replaced by another with its key keeps its
    elements, and what is typed in them, and only what differs is drawn again. */
export function Keyed<T>(props: {
  each: readonly T[];
  by: (item: T) => string | number;
  children: (item: () => T) => JSX.Element;
}) {
  const items = createMemo(() => new Map(props.each.map((item) => [props.by(item), item])));
  return (
    <For each={[...items().keys()]}>
      {(key) => props.children(createMemo<T>((last) => items().get(key) ?? last, items().get(key)!))}
    </For>
  );
}
