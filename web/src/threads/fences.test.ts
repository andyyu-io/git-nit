import { test } from "node:test";
import assert from "node:assert/strict";
import { codeLines, fenceLanguage } from "./fences.ts";
import type { Highlights } from "../highlight/highlight.ts";

test("a fence's language is read from its code's class", () => {
  assert.equal(fenceLanguage(["language-ocaml"]), "ocaml");
  assert.equal(fenceLanguage(["other", "language-c++"]), "c++");
});

test("a fence without a language has none", () => {
  assert.equal(fenceLanguage([]), undefined);
  assert.equal(fenceLanguage(["other"]), undefined);
});

/** Each piece of each line as class:text, or the bare text when it has no class. */
const draw = (text: string, h: Highlights) =>
  codeLines(text, h).map((line) => line.map((p) => (p.class ? `${p.class}:${p.text}` : p.text)));

test("a block's runs are drawn on their lines with their captures' classes", () => {
  const text = "let x = 1\nlet f = g\n";
  const h: Highlights = {
    names: ["keyword", "number", "function.call"],
    lines: [
      [
        [0, 3, 0],
        [8, 9, 1],
      ],
      [
        [0, 3, 0],
        [8, 9, 2],
      ],
      [],
    ],
  };
  assert.deepEqual(draw(text, h), [
    ["hl-keyword:let", " x = ", "hl-number:1"],
    ["hl-keyword:let", " f = ", "hl-function hl-function-call:g"],
    [],
  ]);
});

test("a line without runs is plain", () => {
  assert.deepEqual(draw("(* a *)\nx", { names: ["comment"], lines: [[[0, 7, 0]]] }), [["hl-comment:(* a *)"], ["x"]]);
});

test("the pieces put together are the block's text", () => {
  const text = "a + b\n\n  c";
  const h: Highlights = { names: ["operator"], lines: [[[2, 3, 0]], [], [[2, 3, 0]]] };
  assert.equal(
    codeLines(text, h)
      .map((line) => line.map((p) => p.text).join(""))
      .join("\n"),
    text,
  );
});
