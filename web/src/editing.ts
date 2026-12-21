/* What the comment box's keys and pastes do to its text, as pure functions
   from the text and selection to an edit, which the box makes through
   document.execCommand so that undo still works. */

/** A text and its selection, in UTF-16 units: [start, end), start === end
    for a caret. */
export type Selected = { text: string; start: number; end: number };

/** Replace [from, to) of the text with insert, then select select. */
export type Edit = { from: number; to: number; insert: string; select: { start: number; end: number } };

/** Markdown's markers for strong and emphasized text. */
export type Marker = "**" | "_";

/** Wraps the selection in a marker, leaving any whitespace at its ends outside,
    and keeps the wrapped text selected; with nothing selected, inserts the
    pair and puts the caret between. */
export function wrap(s: Selected, marker: Marker): Edit {
  const selected = s.text.slice(s.start, s.end);
  const inner = selected.trim();
  if (inner === "") {
    const at = s.end;
    return { from: at, to: at, insert: marker + marker, select: { start: at + marker.length, end: at + marker.length } };
  }
  const from = s.start + selected.indexOf(inner);
  const to = from + inner.length;
  const start = from + marker.length;
  return { from, to, insert: marker + inner + marker, select: { start, end: start + inner.length } };
}

const url = /^(?:https?:\/\/|mailto:)\S+$/;

/** Pasting a URL over selected text makes the text a link to it. Undefined,
    to paste as usual, when nothing is selected, the paste isn't a URL, or
    the selection is a URL itself. */
export function linkOnPaste(s: Selected, pasted: string): Edit | undefined {
  const href = pasted.trim();
  const selected = s.text.slice(s.start, s.end);
  if (selected === "" || !url.test(href) || url.test(selected.trim())) return undefined;
  const insert = `[${selected}](${href})`;
  const after = s.start + insert.length;
  return { from: s.start, to: s.end, insert, select: { start: after, end: after } };
}

/** A list item's start: indent, a bullet or a number with its delimiter,
    the spaces after it, and a task's box. */
const item = /^(?<indent>[ \t]*)(?:(?<bullet>[-*+])|(?<number>\d{1,9})(?<delimiter>[.)]))(?<space> +)(?<task>\[[ xX]\] +)?/;

/** Enter in a list item: a new item of the same list after the caret, with
    the next number in a numbered list and an unticked box in a task list;
    on an item with nothing in it, the list ends and the item's marker goes.
    Undefined, for a plain new line, outside a list item, before the end of
    its marker, or with a selection. The items after aren't renumbered. */
export function continueList(s: Selected): Edit | undefined {
  if (s.start !== s.end) return undefined;
  const lineStart = s.text.lastIndexOf("\n", s.start - 1) + 1;
  const next = s.text.indexOf("\n", s.start);
  const lineEnd = next < 0 ? s.text.length : next;
  const line = s.text.slice(lineStart, lineEnd);
  const m = item.exec(line);
  if (!m?.groups) return undefined;
  const g = m.groups;
  if (s.start - lineStart < m[0].length) return undefined;
  if (line.slice(m[0].length).trim() === "")
    return { from: lineStart, to: lineEnd, insert: "", select: { start: lineStart, end: lineStart } };
  const marker = g.bullet ?? `${Number(g.number) + 1}${g.delimiter}`;
  const insert = `\n${g.indent}${marker}${g.space}${g.task === undefined ? "" : "[ ] "}`;
  const after = s.start + insert.length;
  return { from: s.start, to: s.start, insert, select: { start: after, end: after } };
}
