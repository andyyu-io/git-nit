import { test } from "node:test";
import assert from "node:assert/strict";
import { fileView } from "./file-view.ts";

test("markdown is rendered unless the URL asks for its source", () => {
  assert.equal(fileView("docs/a.md", "", undefined), "rendered");
  assert.equal(fileView("docs/a.md", "#a-heading", undefined), "rendered");
  assert.equal(fileView("docs/a.md", "", "source"), "source");
});

test("a line of markdown is shown in its source", () => {
  assert.equal(fileView("docs/a.md", "#L12", undefined), "source");
  assert.equal(fileView("docs/a.md", "#L12", "rendered"), "source");
});

test("a file that isn't markdown has only its source", () => {
  assert.equal(fileView("lib/a.ml", "", undefined), "source");
  assert.equal(fileView("lib/a.ml", "", "rendered"), "source");
});
