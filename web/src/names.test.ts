import { test } from "node:test";
import assert from "node:assert/strict";
import { resolve as resolveNames, role, type Captures, type Names, type Range, type Scope, type Tags } from "./names.ts";

const noTags: Tags = { definitions: [], references: [] };
const noLocals: Captures = { scopes: [], definitions: [], references: [] };

/** Resolved by scope alone. */
const resolve = (text: string, c: Captures) => resolveNames(text, c, noTags);

/** The nth (from 0) place a piece of the text is. */
function at(text: string, piece: string, nth = 0): Range {
  let start = -1;
  for (let i = 0; i <= nth; i++) {
    start = text.indexOf(piece, start + 1);
    assert.notEqual(start, -1, `${piece} isn't in the text ${nth + 1} times`);
  }
  return { start, end: start + piece.length };
}

const scope = (r: Range, inherits: Scope["inherits"] = "inherits"): Scope => ({ ...r, inherits });

/** Each use as line:start→the line:start of its definition, the definitions' own left out. */
function references(l: Names): string[] {
  return l.lines.flatMap((uses, line) =>
    uses
      .filter((u) => role(l, line, u) === "reference")
      .map(([start, , def]) => `${line}:${start}→${l.defs[def]!.line}:${l.defs[def]!.start}`),
  );
}

test("a reference resolves to the definition before it in its scope", () => {
  const text = "let a = 1;\nuse(a);\n";
  const c: Captures = { scopes: [], definitions: [at(text, "a")], references: [at(text, "use"), at(text, "a", 1)] };
  const l = resolve(text, c);
  assert.deepEqual(l.defs, [{ line: 0, start: 4, end: 5 }]);
  assert.deepEqual(l.lines, [[[4, 5, 0]], [[4, 5, 0]], []]);
  assert.deepEqual(references(l), ["1:4→0:4"]);
});

test("a definition that is also captured as a reference is only a definition", () => {
  const text = "let a = 1;\n";
  const l = resolve(text, { scopes: [], definitions: [at(text, "a")], references: [at(text, "a")] });
  assert.deepEqual(l.lines, [[[4, 5, 0]], []]);
  assert.equal(role(l, 0, l.lines[0]![0]!), "definition");
});

test("an inner definition shadows an outer one, inside its scope only", () => {
  const text = "let x;\n{ let x; x; }\nx;\n";
  const c: Captures = {
    scopes: [scope(at(text, "{ let x; x; }"))],
    definitions: [at(text, "x"), at(text, "x", 1)],
    references: [at(text, "x", 2), at(text, "x", 3)],
  };
  assert.deepEqual(references(resolve(text, c)), ["1:9→1:6", "2:0→0:4"]);
});

test("a name is found in an enclosing scope", () => {
  const text = "let x;\n{ { x; } }\n";
  const c: Captures = {
    scopes: [scope(at(text, "{ { x; } }")), scope(at(text, "{ x; }"))],
    definitions: [at(text, "x")],
    references: [at(text, "x", 1)],
  };
  assert.deepEqual(references(resolve(text, c)), ["1:4→0:4"]);
});

test("an isolated scope doesn't see the names around it", () => {
  const text = "x = 1\ndef f\n  x\nend\n";
  const c: Captures = {
    scopes: [scope(at(text, "def f\n  x\nend"), "isolated")],
    definitions: [at(text, "x")],
    references: [at(text, "x", 1)],
  };
  assert.deepEqual(references(resolve(text, c)), []);
});

test("of two definitions in a scope, a reference takes the last before it", () => {
  const text = "x = 1\nx\nx = 2\nx\n";
  const c: Captures = {
    scopes: [],
    definitions: [at(text, "x"), at(text, "x", 2)],
    references: [at(text, "x", 1), at(text, "x", 3)],
  };
  assert.deepEqual(references(resolve(text, c)), ["1:0→0:0", "3:0→2:0"]);
});

test("a name used above its definition resolves to it", () => {
  const text = "f();\nlet f;\n";
  const c: Captures = { scopes: [], definitions: [at(text, "f", 1)], references: [at(text, "f")] };
  assert.deepEqual(references(resolve(text, c)), ["0:0→1:4"]);
});

test("a definition before the reference in an outer scope wins over a later one in an inner scope", () => {
  const text = "let x;\n{ x; let x; }\n";
  const c: Captures = {
    scopes: [scope(at(text, "{ x; let x; }"))],
    definitions: [at(text, "x"), at(text, "x", 2)],
    references: [at(text, "x", 1)],
  };
  assert.deepEqual(references(resolve(text, c)), ["1:2→0:4"]);
});

test("a reference without a definition in the file isn't a use", () => {
  const text = "console.log(1);\n";
  const l = resolve(text, { scopes: [], definitions: [], references: [at(text, "console")] });
  assert.deepEqual(l, { defs: [], lines: [[], []] });
});

test("a parameter is defined in its function's scope, which starts before it", () => {
  const text = "function f(a) { return a; }\nfunction g(a) { return a; }\n";
  const c: Captures = {
    scopes: [
      scope(at(text, "function f(a) { return a; }")),
      scope(at(text, "{ return a; }")),
      scope(at(text, "function g(a) { return a; }")),
      scope(at(text, "{ return a; }", 1)),
    ],
    definitions: [at(text, "a"), at(text, "a", 2)],
    references: [at(text, "a", 1), at(text, "a", 3)],
  };
  assert.deepEqual(references(resolve(text, c)), ["0:23→0:11", "1:23→1:11"]);
});

test("captures two patterns share count once", () => {
  const text = "let a;\na;\n";
  const c: Captures = {
    scopes: [],
    definitions: [at(text, "a"), at(text, "a")],
    references: [at(text, "a", 1), at(text, "a", 1)],
  };
  assert.deepEqual(resolve(text, c).lines, [[[4, 5, 0]], [[0, 1, 0]], []]);
});

test("a tag's reference resolves by name to a definition later in the file", () => {
  const text = "f();\nfunction f() {}\n";
  const tags: Tags = { definitions: [at(text, "f", 2)], references: [at(text, "f")] };
  assert.deepEqual(references(resolveNames(text, noLocals, tags)), ["0:0→1:9"]);
});

test("a reference the scopes don't resolve is looked for among the tags", () => {
  const text = "function f() {}\nmap(f);\n";
  const locals: Captures = { scopes: [], definitions: [], references: [at(text, "f", 1), at(text, "map")] };
  const tags: Tags = { definitions: [at(text, "f", 1)], references: [] };
  assert.deepEqual(references(resolveNames(text, locals, tags)), ["1:4→0:9"]);
});

test("a definition in scope wins over a tag of the same name", () => {
  const text = "function f() {}\n{ let f; f; }\n";
  const locals: Captures = {
    scopes: [scope(at(text, "{ let f; f; }"))],
    definitions: [at(text, "f", 2)],
    references: [at(text, "f", 3)],
  };
  const tags: Tags = { definitions: [at(text, "f", 1)], references: [] };
  assert.deepEqual(references(resolveNames(text, locals, tags)), ["1:9→1:6"]);
});

test("a tag is found from outside the scope its name is defined in", () => {
  const text = "function add() end\nadd()\n";
  const locals: Captures = {
    scopes: [scope(at(text, "function add() end"))],
    definitions: [at(text, "add")],
    references: [at(text, "add", 1)],
  };
  const tags: Tags = { definitions: [at(text, "add")], references: [at(text, "add", 1)] };
  const l = resolveNames(text, locals, tags);
  assert.equal(l.defs.length, 1);
  assert.deepEqual(references(l), ["1:0→0:9"]);
});

test("a tag is found from inside an isolated scope", () => {
  const text = "def foo\nend\ndef bar\n  foo\nend\n";
  const locals: Captures = {
    scopes: [scope(at(text, "def bar\n  foo\nend"), "isolated")],
    definitions: [],
    references: [at(text, "foo", 1)],
  };
  const tags: Tags = { definitions: [at(text, "foo"), at(text, "bar")], references: [] };
  assert.deepEqual(references(resolveNames(text, locals, tags)), ["3:2→0:4"]);
});

test("of tags with one name, a reference takes the last before it, else the first", () => {
  const text = "a();\nfn a(x)\nfn a(y)\na();\n";
  const tags: Tags = {
    definitions: [at(text, "a", 1), at(text, "a", 2)],
    references: [at(text, "a"), at(text, "a", 3)],
  };
  assert.deepEqual(references(resolveNames(text, noLocals, tags)), ["0:0→1:3", "3:0→2:3"]);
});
