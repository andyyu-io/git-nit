import { test } from "node:test";
import assert from "node:assert/strict";
import { byLanguageName } from "./filetype.ts";

const named = (name: string) => byLanguageName(name)?.name;

test("a language is found by its name", () => {
  assert.equal(named("ocaml"), "ocaml");
  assert.equal(named("typescript"), "typescript");
  assert.equal(named("bash"), "bash");
});

test("a language is found by an alias", () => {
  assert.equal(named("shell"), "bash");
  assert.equal(named("golang"), "go");
  assert.equal(named("python3"), "python");
});

test("a language is found by one of its extensions", () => {
  assert.equal(named("ml"), "ocaml");
  assert.equal(named("ts"), "typescript");
  assert.equal(named("js"), "javascript");
  assert.equal(named("sh"), "bash");
  assert.equal(named("py"), "python");
  assert.equal(named("rs"), "rust");
  assert.equal(named("md"), "markdown");
});

test("case doesn't matter", () => {
  assert.equal(named("OCaml"), "ocaml");
  assert.equal(named("TS"), "typescript");
});

test("a name no grammar has finds nothing", () => {
  assert.equal(named("brainfuck"), undefined);
  assert.equal(named(""), undefined);
});
