import { test } from "node:test";
import assert from "node:assert/strict";
import { resolve, role, type Captures, type Locals, type Range, type Scope } from "./locals.ts";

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
function references(l: Locals): string[] {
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
