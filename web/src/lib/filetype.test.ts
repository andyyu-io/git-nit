import { test } from "node:test";
import assert from "node:assert/strict";
import { byLanguageName, byPath } from "./filetype.ts";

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
  assert.equal(named("csharp"), "c-sharp");
});

test("a language is found by one of its extensions", () => {
  assert.equal(named("ml"), "ocaml");
  assert.equal(named("ts"), "typescript");
  assert.equal(named("js"), "javascript");
  assert.equal(named("sh"), "bash");
  assert.equal(named("py"), "python");
  assert.equal(named("rs"), "rust");
  assert.equal(named("md"), "markdown");
  assert.equal(named("cc"), "cpp");
  assert.equal(named("h"), "c");
});

test("case doesn't matter", () => {
  assert.equal(named("OCaml"), "ocaml");
  assert.equal(named("TS"), "typescript");
});

test("a name no grammar has finds nothing", () => {
  assert.equal(named("brainfuck"), undefined);
  assert.equal(named(""), undefined);
});

const pathed = (path: string) => {
  const p = byPath(path);
  return p.kind === "grammar" ? p.grammar.name : p.kind;
};

test("a terraform test file goes by its name, before its .hcl extension", () => {
  assert.equal(pathed("tests/main.tftest.hcl"), "terraform");
  assert.equal(pathed("main.tf"), "terraform");
  assert.equal(pathed("prod.tfvars"), "terraform");
  assert.equal(pathed("image.pkr.hcl"), "hcl");
  assert.equal(pathed("web.nomad"), "hcl");
});

const given = (path: string, attribute: string) => {
  const p = byPath(path, attribute);
  return p.kind === "grammar" ? p.grammar.name : p.kind;
};

test("the language .gitattributes gives counts only for a file we don't recognise", () => {
  assert.equal(given("a.unheard", "C++"), "cpp");
  assert.equal(given("a.clm", "C++"), "clam");
  assert.equal(given("Dockerfile", "C++"), "dockerfile");
  assert.equal(given("a.unheard", "Brainfuck"), "none");
});

test("for a file without an extension, that language comes after its #! line", () => {
  const p = byPath("bin/run", "Python");
  assert.equal(p.kind === "shebang" && p.otherwise?.name, "python");
  const none = byPath("bin/run");
  assert.equal(none.kind === "shebang" && none.otherwise, undefined);
});
