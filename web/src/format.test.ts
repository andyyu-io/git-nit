import { test } from "node:test";
import assert from "node:assert/strict";
import { repository } from "./format.ts";

test("a repository is named by the directory its .git is in", () => {
  assert.deepEqual(repository({ common_dir: "/home/you/dev/io/.git" }), { name: "io", path: "/home/you/dev/io" });
});

test("a bare repository is named by its own directory, without .git", () => {
  assert.deepEqual(repository({ common_dir: "/srv/io.git" }), { name: "io", path: "/srv/io.git" });
  assert.deepEqual(repository({ common_dir: "/srv/io" }), { name: "io", path: "/srv/io" });
});
