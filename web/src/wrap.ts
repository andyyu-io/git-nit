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
