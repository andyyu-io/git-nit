import { onCleanup } from "solid-js";
import { listen } from "./listen";

/** Keeps the keyboard in a text box that is drawn again elsewhere, or moved,
    while it is written in: either takes its focus. */
export type KeptFocus = {
  /** The box was asked for, and takes the focus once drawn. */
  open: () => void;
  /** The box is drawn, for the first time or again. Call it when it is on the page. */
  drawn: (box: HTMLTextAreaElement) => void;
};

export function createKeptFocus(): KeptFocus {
  let box: HTMLTextAreaElement | undefined;
  let opening = false;
  let writing = false;
  /** Whether a press of the mouse or a key is being handled: focus lost then is the user's doing. */
  let pressed = false;
  let frame: number | undefined;
  const press = () => {
    pressed = true;
    window.setTimeout(() => (pressed = false));
  };
  listen(window, "mousedown", press, { capture: true });
  listen(window, "keydown", press, { capture: true });
  const restore = () => {
    if (!writing || !box?.isConnected || document.activeElement !== document.body) return;
    const { selectionStart, selectionEnd } = box;
    box.focus({ preventScroll: true });
    box.setSelectionRange(selectionStart, selectionEnd);
  };
  const soon = () => {
    if (frame !== undefined) cancelAnimationFrame(frame);
    frame = requestAnimationFrame(restore);
  };
  onCleanup(() => frame !== undefined && cancelAnimationFrame(frame));
  return {
    open: () => (opening = true),
    drawn: (now) => {
      const before = box;
      box = now;
      now.addEventListener("focus", () => (writing = true));
      now.addEventListener("blur", (e) => {
        if (box !== now) return;
        if (pressed || e.relatedTarget) writing = false;
        else soon();
      });
      if (opening) {
        opening = false;
        now.focus({ preventScroll: true });
      } else if (writing) {
        if (before) now.setSelectionRange(before.selectionStart, before.selectionEnd);
        restore();
        soon();
      }
    },
  };
}
