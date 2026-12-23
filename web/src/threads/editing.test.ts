import { test } from "node:test";
import assert from "node:assert/strict";
import { continueList, linkOnPaste, wrap, type Edit, type Selected } from "./editing.ts";

/** A text with its selection marked by [ and ], or a caret by |. */
function selected(marked: string): Selected {
  const caret = marked.indexOf("|");
  if (caret >= 0) return { text: marked.slice(0, caret) + marked.slice(caret + 1), start: caret, end: caret };
  const start = marked.indexOf("[");
  const end = marked.indexOf("]") - 1;
  return { text: marked.replace("[", "").replace("]", ""), start, end };
}

/** The text after an edit, with its selection marked as selected reads it. */
function applied(s: Selected, e: Edit | undefined): string | undefined {
  if (!e) return undefined;
  const text = s.text.slice(0, e.from) + e.insert + s.text.slice(e.to);
  const { start, end } = e.select;
  if (start === end) return text.slice(0, start) + "|" + text.slice(start);
  return text.slice(0, start) + "[" + text.slice(start, end) + "]" + text.slice(end);
}

const run = (f: (s: Selected) => Edit | undefined, marked: string) => applied(selected(marked), f(selected(marked)));

test("wrapping a selection keeps the wrapped text selected", () => {
  assert.equal(run((s) => wrap(s, "**"), "a [bold] word"), "a **[bold]** word");
  assert.equal(run((s) => wrap(s, "_"), "a [word]"), "a _[word]_");
});

test("wrapping leaves whitespace at the selection's ends outside", () => {
  assert.equal(run((s) => wrap(s, "**"), "a[ bold ]word"), "a **[bold]** word");
});

test("wrapping nothing puts the caret between the pair", () => {
  assert.equal(run((s) => wrap(s, "**"), "a | b"), "a **|** b");
  assert.equal(run((s) => wrap(s, "_"), "a[ ]b"), "a _|_b");
});

test("pasting a URL over a selection makes a link", () => {
  const s = selected("see [the docs] here");
  assert.equal(applied(s, linkOnPaste(s, "https://example.com/a?b=c\n")), "see [the docs](https://example.com/a?b=c)| here");
  const m = selected("[mail me]");
  assert.equal(applied(m, linkOnPaste(m, "mailto:a@example.com")), "[mail me](mailto:a@example.com)|");
});

test("a paste that isn't a link onto a selection is left to the browser", () => {
  assert.equal(linkOnPaste(selected("a|b"), "https://example.com"), undefined);
  assert.equal(linkOnPaste(selected("[text]"), "not a url"), undefined);
  assert.equal(linkOnPaste(selected("[text]"), "https://example.com has words"), undefined);
  assert.equal(linkOnPaste(selected("[https://old.example]"), "https://example.com"), undefined);
});

test("Enter continues a bulleted list", () => {
  assert.equal(run(continueList, "- one|"), "- one\n- |");
  assert.equal(run(continueList, "  * nested|\nafter"), "  * nested\n  * |\nafter");
  assert.equal(run(continueList, "+   wide|"), "+   wide\n+   |");
});

test("Enter continues a numbered list with the next number", () => {
  assert.equal(run(continueList, "1. one\n2. two|"), "1. one\n2. two\n3. |");
  assert.equal(run(continueList, "9) nine|"), "9) nine\n10) |");
});

test("Enter continues a task list with an unticked box", () => {
  assert.equal(run(continueList, "- [x] done|"), "- [x] done\n- [ ] |");
  assert.equal(run(continueList, "1. [ ] todo|"), "1. [ ] todo\n2. [ ] |");
});

test("Enter inside an item moves the rest of it to the new item", () => {
  assert.equal(run(continueList, "- one| two"), "- one\n- | two");
});

test("Enter on an empty item ends the list", () => {
  assert.equal(run(continueList, "- one\n- |"), "- one\n|");
  assert.equal(run(continueList, "- one\n3. |\nafter"), "- one\n|\nafter");
  assert.equal(run(continueList, "- [ ] |"), "|");
});

test("Enter outside a list item is a plain new line", () => {
  assert.equal(continueList(selected("text|")), undefined);
  assert.equal(continueList(selected("-no space|")), undefined);
  assert.equal(continueList(selected("**bold**|")), undefined);
  assert.equal(continueList(selected("-|")), undefined);
  assert.equal(continueList(selected("|- one")), undefined);
  assert.equal(continueList(selected("- [one]")), undefined);
});
