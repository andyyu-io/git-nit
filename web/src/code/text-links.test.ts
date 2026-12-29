import { test } from "node:test";
import assert from "node:assert/strict";
import type { Highlights } from "../highlight/highlight.ts";
import { linksIn } from "./text-links.ts";

/** Highlights of a line in which each of the texts is a run captured as text.uri. */
function captured(text: string, uris: string[]): Highlights {
  return { names: ["text.uri"], lines: [uris.map((u) => [text.indexOf(u), text.indexOf(u) + u.length, 0])] };
}

const found = (path: string, text: string, uris: string[]) => {
  const linked = linksIn(text, { commit: "abc", path, line: 1 }, captured(text, uris));
  assert.equal(linked.map((l) => l.text).join(""), text);
  return linked.flatMap((l) => (l.to ? [[l.text, l.to.kind, l.to.href]] : []));
};

test("a markdown link to a file goes to its page at the same commit", () => {
  assert.deepEqual(found("docs/a.md", "see [b](b.md) and [c](/c.ml#L3)", ["b.md", "/c.ml#L3"]), [
    ["b.md", "file", "/commits/abc/files/docs/b.md"],
    ["/c.ml#L3", "file", "/commits/abc/files/c.ml#L3"],
  ]);
});

test("a line has links to files and to the web", () => {
  assert.deepEqual(found("a.md", "[x](https://x.example) [b](b.md) https://y.example", ["https://x.example", "b.md"]), [
    ["https://x.example", "url", "https://x.example"],
    ["b.md", "file", "/commits/abc/files/b.md"],
    ["https://y.example", "url", "https://y.example"],
  ]);
});

test("only a markdown file's destinations name files", () => {
  assert.deepEqual(found("a.svelte", '<a href="about">', ["about"]), []);
});

test("a part of a destination isn't a link", () => {
  assert.deepEqual(found("a.md", "[b](a\\_b.md)", ["b.md"]), []);
});
