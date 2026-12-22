import { DrawnLine } from "./drawn-line";
import { nameOf } from "./file-names";
import type { Name, Spot } from "./names";
import type { Pointing } from "./text";

/** A name that can be looked up, under the pointer. */
export type Pointed = { spot: Spot; character: number; name: Name; range: Range };

export function pointedAt(element: HTMLElement, x: number, y: number, spot: Spot): Pointed | undefined {
  const line = new DrawnLine(element);
  const character = line.characterAt(x, y);
  const name = character === undefined ? undefined : nameOf(spot, character);
  return character === undefined || !name ? undefined : { spot, character, name, range: line.range(name) };
}

/** Draws a style.css ::highlight over text without changing its elements.
    Does nothing in a browser that has no such highlights. */
export function mark(highlight: "name-hover" | "name-open", range: Range | undefined) {
  if (typeof Highlight === "undefined" || !CSS.highlights) return;
  if (range) CSS.highlights.set(highlight, new Highlight(range));
  else CSS.highlights.delete(highlight);
}

/** The class of a line's text while the pointer is on a name in it. */
const onName = "on-name";

let over: { element: HTMLElement; spot: Spot; x: number; y: number } | undefined;
let marked: HTMLElement | undefined;
let frame: number | undefined;

function show() {
  frame = undefined;
  const found = over?.element.isConnected ? pointedAt(over.element, over.x, over.y, over.spot) : undefined;
  const element = found && over?.element;
  if (marked !== element) {
    marked?.classList.remove(onName);
    element?.classList.add(onName);
    marked = element;
  }
  mark("name-hover", found?.range);
}

/** Looks at what is under the pointer once a frame, however often it moves. */
function look(at: typeof over) {
  over = at;
  frame ??= requestAnimationFrame(show);
}

/** Shows which names of a line can be clicked, and says when one is. */
export const pointing = (spot: () => Spot, clicked: (e: MouseEvent, at: Pointed) => void): Pointing => ({
  move: (e) =>
    look(e.buttons === 0 ? { element: e.currentTarget, spot: spot(), x: e.clientX, y: e.clientY } : undefined),
  out: (e) => {
    if (!(e.relatedTarget instanceof Node && e.currentTarget.contains(e.relatedTarget))) look(undefined);
  },
  click: (e) => {
    if (getSelection()?.isCollapsed === false) return;
    const at = pointedAt(e.currentTarget, e.clientX, e.clientY, spot());
    if (at) clicked(e, at);
  },
});
