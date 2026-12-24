/** How tall a peek is, in px: always the same, so that nothing in it moves the code around it. */
export const peekHeight = 360;

/** How far to scroll down, in px, to show all of a peek, or as much as fits
    with the line it is under still in the window. Both are from the window's top. */
export const scrollToShow = (lineTop: number, peekBottom: number, windowHeight: number): number =>
  Math.max(0, Math.min(peekBottom - windowHeight, lineTop));

/** How far to scroll a list, in px, to show an entry that is under its
    headings or past its end. All are from the window's top. */
export function scrollIntoList(entry: { top: number; bottom: number }, list: { top: number; bottom: number }): number {
  if (entry.top < list.top) return entry.top - list.top;
  return Math.max(0, entry.bottom - list.bottom);
}

/** The first line drawn, from 0, and the one after the last, of lines of one
    height scrolled to `top` in a box, with `spare` more each way. */
export function linesIn(
  { top, height }: { top: number; height: number },
  lineHeight: number,
  count: number,
  spare: number,
): { first: number; end: number } {
  const first = Math.max(0, Math.min(count, Math.floor(top / lineHeight) - spare));
  return { first, end: Math.min(count, Math.ceil((top + height) / lineHeight) + spare) };
}

/** Rows with one more after the row at `index`. */
export const withAfter = <Row>(rows: readonly Row[], index: number, row: Row): Row[] => [
  ...rows.slice(0, index + 1),
  row,
  ...rows.slice(index + 1),
];
