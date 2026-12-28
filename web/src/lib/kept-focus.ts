import { onMount } from "solid-js";
import { listen } from "./listen";

/** Keeps the keyboard in a text box of a list whose rows are moved or drawn
    again, which takes its focus. [again] finds the box drawn in place of one
    that is gone. Leaving the box by the pointer or a key is let be. */
export function keepFocus(list: () => HTMLElement, again: () => HTMLTextAreaElement | null) {
  let box: HTMLTextAreaElement | undefined;
  const restore = () => {
    if (!box || document.activeElement !== document.body) return;
    const to = box.isConnected ? box : again();
    if (!to) return;
    const { selectionStart, selectionEnd } = box;
    to.focus({ preventScroll: true });
    to.setSelectionRange(selectionStart, selectionEnd);
  };
  onMount(() => {
    listen(document, "focusin", ({ target }) => {
      box = target instanceof HTMLTextAreaElement && list().contains(target) ? target : undefined;
    });
    listen(document, "focusout", () => {
      if (box) requestAnimationFrame(restore);
    });
    const leave = (e: Event) => {
      if (e.target !== box) box = undefined;
    };
    listen(window, "pointerdown", leave, { capture: true });
    listen(
      window,
      "keydown",
      (e) => {
        if (e.key === "Tab" || e.key === "Escape") box = undefined;
      },
      { capture: true },
    );
  });
}
