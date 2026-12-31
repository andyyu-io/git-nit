import { test } from "node:test";
import assert from "node:assert/strict";
import type * as A from "../api.ts";
import { fileBlobs, isViewed } from "./viewed.ts";
import { version } from "../code/testing.ts";

test("a file is viewed while it has the blobs it was ticked with", () => {
  const blob = (path: string, b: A.BlobId): A.FileVersion => ({ ...version(path), blob: b });
  const f: A.FileDiff = {
    status: { kind: "Modified" },
    old: blob("a.ml", "1"),
    new_: blob("a.ml", "2"),
    changes: { kind: "Binary" },
    generated: false,
  };
  const ticked = (path: string, blobs: A.FileBlobs) => new Map([[path, { path, blobs }]]);
  const changed = (old_blob: A.BlobId, new_blob: A.BlobId): A.FileBlobs => ({
    kind: "Changed",
    value: { old_blob, new_blob },
  });
  assert.equal(isViewed(new Map(), f), false);
  assert.equal(isViewed(ticked("a.ml", changed("1", "2")), f), true);
  assert.equal(isViewed(ticked("a.ml", changed("1", "3")), f), false);
  assert.equal(isViewed(ticked("a.ml", changed("0", "2")), f), false);
  assert.equal(isViewed(ticked("b.ml", changed("1", "2")), f), false);
  assert.equal(isViewed(ticked("a.ml", { kind: "Added", value: "2" }), f), false);
  const deleted: A.FileDiff = { ...f, status: { kind: "Deleted" }, new_: undefined };
  assert.equal(isViewed(ticked("a.ml", { kind: "Deleted", value: "1" }), deleted), true);
  assert.equal(isViewed(ticked("a.ml", changed("1", "2")), deleted), false);
  const added: A.FileDiff = { ...f, status: { kind: "Added" }, old: undefined };
  assert.equal(isViewed(ticked("a.ml", { kind: "Added", value: "2" }), added), true);
  assert.equal(isViewed(ticked("a.ml", { kind: "Deleted", value: "2" }), added), false);
});

test("a file's blobs are the sides it is on", () => {
  const f: A.FileDiff = {
    status: { kind: "Modified" },
    old: { ...version("a.ml"), blob: "1" },
    new_: { ...version("a.ml"), blob: "2" },
    changes: { kind: "Binary" },
    generated: false,
  };
  assert.deepEqual(fileBlobs(f), { kind: "Changed", value: { old_blob: "1", new_blob: "2" } });
  assert.deepEqual(fileBlobs({ ...f, old: undefined }), { kind: "Added", value: "2" });
  assert.deepEqual(fileBlobs({ ...f, new_: undefined }), { kind: "Deleted", value: "1" });
  assert.throws(() => fileBlobs({ ...f, old: undefined, new_: undefined }));
});
