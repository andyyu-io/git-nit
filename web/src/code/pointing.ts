import { createSignal } from "solid-js";
import { DrawnLine } from "./drawn-line";
import { fileNames } from "./file-names";
import { nameAt, namesOf, sameSymbols, type Name, type Spot, type Symbols } from "./names";
import type { Pointing } from "./text";

/** A name that can be looked up, under the pointer. */
export type Pointed = { spot: Spot; character: number; name: Name; symbols: Symbols; range: Range };

export function pointedAt(element: HTMLElement, x: number, y: number, spot: Spot): Pointed | undefined {
  const names = fileNames(spot);
  if (!names) return undefined;
  const line = new DrawnLine(element);
  const character = line.characterAt(x, y);
  const known = character === undefined ? undefined : nameAt(names.lines.get(spot.line) ?? [], character);
  if (character === undefined || !known) return undefined;
  const { start, end, symbols } = known;
  const name = { start, end };
  return { spot, character, name, symbols: { index: names.index, symbols }, range: line.range(name) };
}

const hasHighlights = typeof Highlight !== "undefined" && CSS.highlights !== undefined;

/** Draws a peek.css ::highlight over text without changing its elements.
    Does nothing in a browser that has no such highlights. */
export function mark(highlight: "name-open", range: Range | undefined) {
  if (!hasHighlights) return;
  if (!range) {
    CSS.highlights.delete(highlight);
    return;
  }
  const drawn = new Highlight(range);
  drawn.priority = 1;
  CSS.highlights.set(highlight, drawn);
}

const hoverMarks = hasHighlights ? new Highlight() : undefined;
if (hoverMarks) CSS.highlights.set("name-hover", hoverMarks);

/** Marks names of what is under the pointer, until what it returns is called. */
export function markHovered(ranges: readonly Range[]): () => void {
  for (const range of ranges) hoverMarks?.add(range);
  return () => {
    for (const range of ranges) hoverMarks?.delete(range);
  };
}

/** The class of a line's text while the pointer is on a name in it. */
const onName = "on-name";

let over: { element: HTMLElement; spot: Spot; x: number; y: number } | undefined;
let marked: HTMLElement | undefined;
let frame: number | undefined;

/** What the name under the pointer is a name of. */
const [hovered, setHovered] = createSignal<Symbols | undefined>(undefined, { equals: sameSymbols });

const sameName = (a: Pointed | undefined, b: Pointed | undefined): boolean =>
  a === b ||
  (a !== undefined &&
    b !== undefined &&
    a.spot.commit === b.spot.commit &&
    a.spot.path === b.spot.path &&
    a.spot.line === b.spot.line &&
    a.name.start === b.name.start &&
    sameSymbols(a.symbols, b.symbols));

/** The name under the pointer, whichever of its characters the pointer is on. */
const [pointed, setPointed] = createSignal<Pointed | undefined>(undefined, { equals: sameName });
export { pointed };

/** The names on a line that are of what the name under the pointer is of. */
export function hoveredOn(spot: Spot): readonly Name[] {
  const symbols = hovered();
  const names = symbols && fileNames(spot);
  return names ? namesOf(names, spot.line, symbols) : [];
}

function show() {
  frame = undefined;
  const found = over?.element.isConnected ? pointedAt(over.element, over.x, over.y, over.spot) : undefined;
  const element = found && over?.element;
  if (marked !== element) {
    marked?.classList.remove(onName);
    element?.classList.add(onName);
    marked = element;
  }
  setHovered(found?.symbols);
  setPointed(found);
}

/** Looks at what is under the pointer once a frame, however often it moves. */
function look(at: typeof over) {
  over = at;
  frame ??= requestAnimationFrame(show);
}

/** Forgets a line that is about to go, as the pointer never leaves it. */
export function undrawn(element: HTMLElement) {
  if (over?.element === element) look(undefined);
}

/** Shows which names of a line can be clicked, and says when one is. */
export const pointing = (spot: () => Spot, clicked: (e: MouseEvent, at: Pointed) => void): Pointing => ({
  spot,
  move: (e) =>
    look(e.buttons === 0 ? { element: e.currentTarget, spot: spot(), x: e.clientX, y: e.clientY } : undefined),
  out: (e) => {
    if (!(e.relatedTarget instanceof Node && e.currentTarget.contains(e.relatedTarget))) look(undefined);
  },
  click: (e) => {
    if (e.target instanceof Element && e.target.closest("a")) return;
    if (getSelection()?.isCollapsed === false) return;
    const at = pointedAt(e.currentTarget, e.clientX, e.clientY, spot());
    if (at) clicked(e, at);
  },
});
