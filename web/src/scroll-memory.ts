import { createEffect, on, onCleanup, onMount } from "solid-js";
import { useBeforeLeave } from "@solidjs/router";
import type { Virtualizer } from "@tanstack/solid-virtual";

/* A page of code keeps its place in the browser's history entry, so that Back
   returns to it: the browser's own scrolling can't, as the page is short until
   its files are read, and loses what was unfolded. */

export type RowKey = string | number;

/** Where a page is scrolled to: above its rows, or by the row at the top of the
    window and how far it is from there, in px. */
type At = { kind: "above"; y: number } | { kind: "row"; key: RowKey; offset: number };

/** A page's place, with what it shows, as only that can go back to it. */
type Place<Folds> = { what: string; at: At; folds: Folds };

type Page<Folds> = {
  /** Names what the page shows. */
  what: () => string;
  virtualizer: Virtualizer<Window, Element>;
  /** Where the rows start, in px from the page's top. */
  margin: () => number;
  /** Read so that the place is found again when the rows change. */
  rows: () => readonly unknown[];
  keyOf: (row: number) => RowKey;
  /** What is folded and unfolded, and how to do it again. */
  folds: () => Folds;
  fold: (folds: Folds) => void;
};

/** How long scrolling and folding have stopped before the place is kept, in ms: browsers limit how often history changes. */
const stillFor = 100;

/** How long rows that come in late are allowed for, in ms, unless the page is scrolled first. */
const holdFor = 3000;

const field = "codePlace";

const scrolls = ["wheel", "touchstart", "pointerdown", "keydown"] as const;

/** Keeps a page's place, and goes back to it when the page is come back to. */
export function useScrollMemory<Folds>(page: Page<Folds>): { returning: () => boolean } {
  const recall = () => (history.state as Record<typeof field, Place<Folds> | undefined> | null)?.[field];
  let held: Place<Folds> | undefined;
  let folded = false;
  let holding: number | undefined;
  let still: number | undefined;

  const at = (): At => {
    const y = window.scrollY;
    const top = y <= page.margin() ? undefined : page.virtualizer.getVirtualItems().find((item) => item.end > y);
    return top ? { kind: "row", key: page.keyOf(top.index), offset: top.start - y } : { kind: "above", y };
  };
  const keep = () => {
    window.clearTimeout(still);
    if (held) return;
    const place: Place<Folds> = { what: page.what(), at: at(), folds: page.folds() };
    history.replaceState({ ...history.state, [field]: place }, "");
  };
  const release = () => {
    window.clearTimeout(holding);
    held = undefined;
  };
  const top = (to: At): number | undefined => {
    switch (to.kind) {
      case "above":
        return to.y;
      case "row": {
        const row = page.rows().findIndex((_, i) => page.keyOf(i) === to.key);
        if (row < 0) return undefined;
        /** The rows are laid out again only after the margin has changed. */
        const { measurementsCache, options } = page.virtualizer;
        return measurementsCache[row]!.start - options.scrollMargin + page.margin() - to.offset;
      }
    }
  };
  const returning = () => held !== undefined && held.what === page.what();
  const goBack = () => {
    if (!held || !returning()) return;
    if (!folded) {
      folded = true;
      page.fold(held.folds);
    }
    const y = top(held.at);
    if (y !== undefined && Math.abs(y - window.scrollY) >= 1) window.scrollTo(0, y);
  };
  const hold = () => {
    window.clearTimeout(still);
    release();
    held = recall();
    folded = false;
    if (held) holding = window.setTimeout(release, holdFor);
  };
  const onPopState = () => {
    hold();
    goBack();
  };
  const onScroll = () => {
    window.clearTimeout(still);
    still = window.setTimeout(keep, stillFor);
  };

  hold();
  createEffect(on([page.what, page.rows, page.margin, () => page.virtualizer.getTotalSize()], goBack));
  createEffect(on(page.folds, onScroll, { defer: true }));
  useBeforeLeave((e) => {
    /** A number is a step through the history, which has been taken already. */
    if (typeof e.to === "string") keep();
    release();
  });
  onMount(() => {
    const before = history.scrollRestoration;
    history.scrollRestoration = "manual";
    window.addEventListener("popstate", onPopState);
    window.addEventListener("scroll", onScroll, { passive: true });
    for (const kind of scrolls) window.addEventListener(kind, release, { passive: true, capture: true });
    onCleanup(() => {
      history.scrollRestoration = before;
      window.removeEventListener("popstate", onPopState);
      window.removeEventListener("scroll", onScroll);
      for (const kind of scrolls) window.removeEventListener(kind, release, { capture: true });
      window.clearTimeout(still);
      release();
    });
  });
  return { returning };
}
