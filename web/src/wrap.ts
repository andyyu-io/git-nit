/** How the diff shows a line too long for its column: wrapped onto more
    rows, or on one row with the diff scrolling sideways. */
export type Wrapping = "wrap" | "scroll";

const key = "git-nit.wrapping";

/** The choice kept in the browser; wrapping when none is kept. */
export function readWrapping(stored: string | null): Wrapping {
  switch (stored) {
    case "scroll":
      return "scroll";
    case null:
    case "wrap":
      return "wrap";
    default:
      console.warn("unknown line wrapping kept in localStorage", stored);
      return "wrap";
  }
}

export const storedWrapping = (): Wrapping => readWrapping(localStorage.getItem(key));

export const storeWrapping = (w: Wrapping) => localStorage.setItem(key, w);

/** The columns a line takes in a monospace font, with tabs to the next multiple of `tabSize`. */
export function columns(text: string, tabSize = 8): number {
  let n = 0;
  for (const c of text) n = c === "\t" ? n + tabSize - (n % tabSize) : n + 1;
  return n;
}

/** The rows a line of `columns` takes when wrapped at `width`, if it breaks
    only where it must: at least one, for an empty line. */
export function wrappedRows(columns: number, width: number): number {
  if (width < 1) throw new Error(`a line can't wrap at ${width} columns`);
  return Math.max(1, Math.ceil(columns / width));
}
