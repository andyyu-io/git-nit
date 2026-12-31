import { test } from "node:test";
import assert from "node:assert/strict";
import { createRoot, createSignal } from "solid-js";
import type { ParsedFile } from "../code/diffs.ts";
import { version } from "../code/testing.ts";
import { createCollapsedFiles } from "./collapsed-files.ts";

const parsed = (path: string, generated: boolean): ParsedFile => ({
  file: {
    status: { kind: "Modified" },
    old: version(path),
    new_: version(path),
    changes: { kind: "Text", value: "" },
    generated,
  },
  hunks: [],
  additions: 0,
  deletions: 0,
});

const plain = parsed("a.ml", false);
const generated = parsed("b.ml", true);
const other = parsed("c.ml", true);

/** A diff whose generated files start collapsed, then its viewed ones once they are known. */
function shown(first: ParsedFile[], restore?: string[]) {
  return createRoot(() => {
    const [files, setFiles] = createSignal(first);
    const [viewed, setViewed] = createSignal<ReadonlySet<ParsedFile>>();
    const collapsed = createCollapsedFiles(files);
    if (restore) collapsed.restore(restore);
    collapsed.start(() => (index) => files()[index]!.file.generated);
    collapsed.start(() => {
      const v = viewed();
      return v && ((index) => v.has(files()[index]!));
    });
    return { collapsed, setFiles, view: (...fs: ParsedFile[]) => setViewed(new Set(fs)) };
  });
}

test("a generated file starts collapsed, and a viewed one once that is known", () => {
  const { collapsed, view } = shown([plain, generated]);
  assert.deepEqual(collapsed.saved(), ["b.ml"]);
  view(plain);
  assert.deepEqual(collapsed.saved(), ["a.ml", "b.ml"]);
});

test("a generated file that was opened stays open when the viewed ones are known", () => {
  const { collapsed, view } = shown([plain, generated]);
  collapsed.toggle(1);
  view(plain);
  assert.deepEqual(collapsed.saved(), ["a.ml"]);
});

test("a generated file that was opened stays open when other files are shown beside it", () => {
  const { collapsed, setFiles } = shown([plain, generated]);
  collapsed.toggle(1);
  setFiles([plain, generated, other]);
  assert.deepEqual(collapsed.saved(), ["c.ml"]);
  setFiles([plain, generated]);
  assert.deepEqual(collapsed.saved(), []);
});

test("restored files stay as they were left", () => {
  const { collapsed, view } = shown([plain, generated], []);
  view(plain);
  assert.deepEqual(collapsed.saved(), []);
});
