import { test } from "node:test";
import assert from "node:assert/strict";
import type * as A from "../api";
import { parse } from "../code/diffs.ts";
import { version } from "../code/testing.ts";
import { entryThread, mainWrite, undrawnThreads, type Drafting } from "./draft.ts";

const entry = (id: number, action: A.DraftAction): A.DraftEntry => ({
  id,
  snapshot: 1,
  drafted_at: "2026-01-01T00:00:00Z",
  action,
});

const starting = (id: number, path: string, anchor: A.Anchor["kind"]): A.DraftEntry => {
  const lines = { path, line_start: 1, line_end: 1 };
  return entry(id, {
    kind: "Start_thread",
    value: {
      ...lines,
      side: { kind: "New" },
      quoted: "a",
      body: "why?",
      anchor: anchor === "Outdated" ? { kind: anchor } : { kind: anchor, value: lines },
    },
  });
};

const reply = entry(8, { kind: "Reply", value: { thread: 3, body: "done" } });

const setState = entry(9, { kind: "Set_state", value: { thread: 4, state: { kind: "Resolved" } } });

const drafting = (entries: A.DraftEntry[]): Drafting => {
  const unused = () => Promise.reject(new Error("only the entries are read"));
  return { review: 1, entries, add: unused, publish: unused, edit: unused, discard: unused, submit: unused, commentOnReview: unused };
};

const files = parse({
  from_: "0",
  to_: "1",
  files: [
    {
      status: { kind: "Modified" },
      old: version("a.ts"),
      new_: version("a.ts"),
      changes: { kind: "Text", value: "@@ -1 +1 @@\n-a\n+b\n" },
      generated: false,
    },
  ],
});

const undrawn = (entries: A.DraftEntry[], read: typeof files | undefined) =>
  undrawnThreads(drafting(entries), read).map((t) => t.entry.id);

test("an outdated drafted thread is undrawn, even before the files are read", () => {
  const entries = [starting(1, "a.ts", "Outdated"), starting(2, "a.ts", "Current")];
  assert.deepEqual(undrawn(entries, undefined), [1]);
  assert.deepEqual(undrawn(entries, files), [1]);
});

test("a drafted thread in a file the diff doesn't have is undrawn once the files are read", () => {
  const entries = [starting(1, "a.ts", "Modified"), starting(2, "b.ts", "Current")];
  assert.deepEqual(undrawn(entries, undefined), []);
  assert.deepEqual(undrawn(entries, files), [2]);
});

test("a box's green button publishes at once until you have started a review, then adds to it", () => {
  const writes = { add: () => Promise.resolve(), publish: () => Promise.resolve() };
  assert.equal(mainWrite({ ...drafting([]), ...writes }), writes.publish);
  assert.equal(mainWrite({ ...drafting([reply]), ...writes }), writes.add);
});

test("replies and changes of state are of published threads, never undrawn", () => {
  assert.deepEqual(undrawn([reply, setState], files), []);
  assert.deepEqual([reply, setState, starting(1, "a.ts", "Current")].map(entryThread), [3, 4, undefined]);
});
