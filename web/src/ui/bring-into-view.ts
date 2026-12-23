import type { Virtualizer } from "@tanstack/solid-virtual";

/** Scrolls a row to the middle of the window, unless all of it is on screen already. */
export function bringIntoView(virtualizer: Virtualizer<Window, Element>, row: number) {
  const { start, end } = virtualizer.measurementsCache[row]!;
  const inView = start >= window.scrollY && end <= window.scrollY + window.innerHeight;
  if (!inView) virtualizer.scrollToIndex(row, { align: "center" });
}
