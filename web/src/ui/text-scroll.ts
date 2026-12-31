import { onCleanup, onMount } from "solid-js";
import { useBeforeLeave } from "@solidjs/router";
import { listen, onResize } from "../lib/listen";
import { holdFor, scrolls, stillFor } from "./scroll-memory";

/* A page of text, all of it drawn, keeps how far it is scrolled in the
   browser's history entry, so that Back returns there, as scroll-memory.ts does
   for a page of code. */

const field = "textPlace";

/** Scrolls to the place kept, or else to what the URL's fragment names, and
    stays there for a while as images come in, unless the page is scrolled. */
export function useTextScroll(text: {
  element: () => HTMLElement;
  /** What a fragment names in the text, if it names something. */
  named: (hash: string) => Element | undefined;
}): void {
  const recall = () => (history.state as Record<typeof field, number | undefined> | null)?.[field];
  let held: (() => number | undefined) | undefined;
  let holding: number | undefined;
  let still: number | undefined;

  const keep = () => {
    window.clearTimeout(still);
    if (!held) history.replaceState({ ...history.state, [field]: window.scrollY }, "");
  };
  const release = () => {
    window.clearTimeout(holding);
    held = undefined;
  };
  const goThere = () => {
    const y = held?.();
    if (y !== undefined && Math.abs(y - window.scrollY) >= 1) window.scrollTo(0, y);
  };
  const hold = (place: () => number | undefined) => {
    release();
    held = place;
    holding = window.setTimeout(() => {
      release();
      keep();
    }, holdFor);
    goThere();
  };
  const holdNamed = () => {
    const at = text.named(window.location.hash);
    if (at) hold(() => at.getBoundingClientRect().top + window.scrollY);
  };
  const arrive = () => {
    const y = recall();
    if (y === undefined) holdNamed();
    else hold(() => y);
  };
  /** The router has changed the URL by the next frame, or left it if it is the same. */
  const onClick = (e: MouseEvent) => {
    const link = (e.target as Element).closest('a[href^="#"]');
    if (link && !(e.metaKey || e.ctrlKey || e.shiftKey || e.altKey)) requestAnimationFrame(holdNamed);
  };
  const onScroll = () => {
    window.clearTimeout(still);
    still = window.setTimeout(keep, stillFor);
  };

  useBeforeLeave((e) => {
    release();
    /** A number is a step through the history, which has been taken already. */
    if (typeof e.to === "string") keep();
  });
  onMount(() => {
    const before = history.scrollRestoration;
    history.scrollRestoration = "manual";
    const element = text.element();
    arrive();
    onResize(element, goThere);
    element.addEventListener("click", onClick);
    listen(window, "popstate", arrive);
    listen(window, "scroll", onScroll, { passive: true });
    for (const kind of scrolls) listen(window, kind, release, { passive: true, capture: true });
    onCleanup(() => {
      history.scrollRestoration = before;
      window.clearTimeout(still);
      release();
    });
  });
}
