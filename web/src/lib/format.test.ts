import { test } from "node:test";
import assert from "node:assert/strict";
import { elapsed, repository } from "./format.ts";

test("a repository is named by the directory its .git is in", () => {
  assert.deepEqual(repository({ common_dir: "/home/you/dev/io/.git" }), { name: "io", path: "/home/you/dev/io" });
});

test("a bare repository is named by its own directory, without .git", () => {
  assert.deepEqual(repository({ common_dir: "/srv/io.git" }), { name: "io", path: "/srv/io.git" });
  assert.deepEqual(repository({ common_dir: "/srv/io" }), { name: "io", path: "/srv/io" });
});

test("elapsed time has two units at most, and never counts down", () => {
  const since = "2026-01-01T00:00:00Z";
  const after = (seconds: number) => elapsed(since, Date.parse(since) + seconds * 1000);
  assert.deepEqual([-5, 8.9, 60, 70, 3725].map(after), ["0s", "8s", "1m 0s", "1m 10s", "1h 2m"]);
});
