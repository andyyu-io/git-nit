import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdirSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import type * as A from "../api.ts";
import * as client from "./client.ts";
import { ApiError } from "./failure.ts";
import { cli, git, serve, tempRepo } from "./testing.ts";

/* A SCIP index, written as protobuf by hand: see lib/scip/scip.proto. */

const varint = (n: number): number[] => (n < 128 ? [n] : [(n & 127) | 128, ...varint(n >>> 7)]);
const bytes = (field: number, b: readonly number[]) => [...varint((field << 3) | 2), ...varint(b.length), ...b];
const text = (field: number, s: string) => bytes(field, [...Buffer.from(s)]);
const number = (field: number, n: number) => [...varint(field << 3), ...varint(n)];

const utf16 = 2;
const definition = 1;
const symbol = "test . . . f().";

const occurrence = (line: number, start: number, end: number, roles: number) =>
  bytes(2, [...bytes(1, [line, start, end].flatMap(varint)), ...text(2, symbol), ...number(3, roles)]);

const document = (path: string, ...occurrences: number[][]) =>
  bytes(2, [...text(1, path), ...occurrences.flat(), ...number(6, utf16)]);

const index = (root: string, ...documents: number[][]) =>
  Buffer.from([...bytes(1, text(3, `file://${root}`)), ...documents.flat()]);

test("a name is located at an indexed commit, through a path that needs escaping", async () => {
  const dir = tempRepo();
  const uses = "a dir/é#&%.ml";
  git(dir, "commit", "-q", "--allow-empty", "-m", "empty");
  const empty = git(dir, "rev-parse", "HEAD").trim();
  mkdirSync(join(dir, "a dir"));
  writeFileSync(join(dir, "f.ml"), "let f = 1\n");
  writeFileSync(join(dir, uses), "\nlet g = f\n");
  writeFileSync(join(dir, ".git-nit"), "[index]\n\tcommand = cp .git/test.scip $SCIP_OUTDIR\n");
  git(dir, "add", ".");
  git(dir, "commit", "-qm", "f");
  const root = git(dir, "rev-parse", "--show-toplevel").trim();
  writeFileSync(
    join(dir, ".git", "test.scip"),
    index(root, document("f.ml", occurrence(0, 4, 5, definition)), document(uses, occurrence(1, 8, 9, 0))),
  );
  cli(dir, "you", "index", "allow");
  cli(dir, "you", "index", "run");
  const indexed = git(dir, "rev-parse", "HEAD").trim();
  git(dir, "worktree", "add", "-q", "--detach", ".git/indexed", indexed);
  git(dir, "commit", "-q", "--allow-empty", "-m", "not indexed");
  const later = git(dir, "rev-parse", "HEAD").trim();

  const server = await serve(dir, "you");
  const browserless = globalThis.fetch;
  globalThis.fetch = (path, init) => browserless(new URL(String(path), server.url), init);
  try {
    const locate = (query: client.SymbolQuery, commit = indexed) =>
      client.locate(commit, query, uses, { line: 2, character: 9 });
    const f: A.Location = { path: "f.ml", range: { start: { line: 1, character: 5 }, end_: { line: 1, character: 6 } } };
    const use: A.Location = { path: uses, range: { start: { line: 2, character: 9 }, end_: { line: 2, character: 10 } } };
    assert.deepEqual(await locate("definition"), [f]);
    assert.deepEqual(await locate("references"), [use]);
    assert.deepEqual(await locate("implementation"), []);
    assert.deepEqual(await client.locate(indexed, "definition", uses, { line: 1, character: 1 }), []);
    await assert.rejects(
      locate("definition", later),
      (e) => e instanceof ApiError && e.status === 404 && e.code === "commit_not_indexed",
    );

    const inUses = await client.names(indexed, uses);
    const [name] = inUses.names;
    assert.deepEqual(inUses.names, [{ range: use.range, symbols: name!.symbols }]);
    assert.equal(name!.symbols.length, 1);
    assert.deepEqual(await client.names(indexed, "f.ml"), {
      indexed_at: inUses.indexed_at,
      names: [{ range: f.range, symbols: name!.symbols }],
    });
    await assert.rejects(client.names(later, uses), (e) => e instanceof ApiError && e.code === "commit_not_indexed");
    assert.deepEqual(await client.diffOrder(empty, indexed), [".git-nit", "f.ml", uses]);
    assert.deepEqual(await client.indexState(indexed), { kind: "Indexed" });
    assert.deepEqual(await client.indexState(later), { kind: "Not_followed" });

    const file = await client.file(later, uses);
    assert.equal(file.path, uses);
    assert.equal(await client.blob(file.blob), "\nlet g = f\n");
  } finally {
    globalThis.fetch = browserless;
    server.stop();
    rmSync(dir, { recursive: true, force: true });
  }
});
