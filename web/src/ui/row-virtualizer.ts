import { createSignal, onMount } from "solid-js";
import { createWindowVirtualizer } from "@tanstack/solid-virtual";
import { onResize } from "../lib/listen";
import type { RowKey } from "./scroll-memory";

/** Draws only the rows of a page that are near the window. */
export function createRowVirtualizer<Row>(page: {
  rows: () => readonly Row[];
  keyOf: (row: Row, index: number) => RowKey;
  /** A row's height, or an estimate until it is measured. */
  height: (row: Row) => number;
  /** The element the rows are in. */
  list: () => HTMLElement;
}) {
  const [margin, setMargin] = createSignal(0);
  const virtualizer = createWindowVirtualizer({
    get count() {
      return page.rows().length;
    },
    estimateSize: (i) => page.height(page.rows()[i]!),
    /** A new function for each layout, so the virtualizer lays the rows out
        again but keeps the heights it has measured. */
    get getItemKey() {
      const rows = page.rows();
      return (i: number) => page.keyOf(rows[i]!, i);
    },
    get scrollMargin() {
      return margin();
    },
    overscan: 30,
  });
  /** What is above the rows can come and go, which resizes the page. */
  onMount(() => {
    const place = () => {
      const top = page.list().getBoundingClientRect().top + window.scrollY;
      if (Math.abs(top - margin()) >= 0.5) setMargin(top);
    };
    place();
    onResize(document.body, place);
  });
  /** `margin` is where the rows start, in px from the page's top. */
  return { virtualizer, margin };
}
