import { test } from "node:test";
import assert from "node:assert/strict";
import { fileNamed } from "./destination.ts";

const from = "docs/guide/start.md";
const names = (destination: string, path: string, line?: number) =>
  assert.deepEqual(fileNamed(destination, from), { path, line }, destination);

test("a destination is read from the file's directory", () => {
  names("next.md", "docs/guide/next.md");
  names("./next.md", "docs/guide/next.md");
  names("../api/x.md", "docs/api/x.md");
  names("../../README.md", "README.md");
  assert.deepEqual(fileNamed("BUILDING.md", "README.md"), { path: "BUILDING.md", line: undefined });
});

test("a destination after a slash is read from the root", () => {
  names("/lib/a.ml", "lib/a.ml");
});

test("a fragment or a query isn't in the path, and #L names a line", () => {
  names("next.md#a-heading", "docs/guide/next.md");
  names("img.png?raw=true", "docs/guide/img.png");
  names("/lib/a.ml#L12", "lib/a.ml", 12);
  names("/lib/a.ml#L12-L20", "lib/a.ml");
});

test("escapes and angle brackets are read", () => {
  names("a%20b.md", "docs/guide/a b.md");
  names("<a b.md>", "docs/guide/a b.md");
});

test("what isn't a file of the repository names none", () => {
  for (const destination of [
    "https://example.com/a.md",
    "//example.com/a.md",
    "mailto:a@example.com",
    "javascript:alert(1)",
    "#heading",
    "",
    "<>",
    "/",
    "..",
    "../api/",
    "../../../outside.md",
    "%zz.md",
  ])
    assert.equal(fileNamed(destination, from), undefined, destination);
});
