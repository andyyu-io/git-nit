import { createSignal, onCleanup } from "solid-js";

/** As long as .line-flash takes in file-page.css, in ms. */
const flashMs = 1400;

/** What was just gone to, for as long as it is drawn standing out. */
export function createFlash<T>(): { flashed: () => T | undefined; flash: (to: T) => void } {
  const [flashed, setFlashed] = createSignal<T>();
  let timer: number | undefined;
  let frame = 0;
  const stop = () => {
    cancelAnimationFrame(frame);
    window.clearTimeout(timer);
    setFlashed(undefined);
  };
  /** From the next frame, so that a line still flashing starts again. */
  const flash = (to: T) => {
    stop();
    frame = requestAnimationFrame(() => {
      setFlashed(() => to);
      timer = window.setTimeout(stop, flashMs);
    });
  };
  onCleanup(stop);
  return { flashed, flash };
}
