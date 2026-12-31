import { test } from "node:test";
import assert from "node:assert/strict";
import { pieces, piecesOf } from "./pieces.ts";

test("a text of a line has the parts of the pieces that are in it", () => {
  const line = pieces("// see url!", [[0, 11, 0]], ["comment"], [
    { text: "// see u", changed: false },
    { text: "rl!", changed: true },
  ]);
  const comment = (text: string, changed: boolean) => ({ text, class: "hl-comment", changed });
  assert.deepEqual(piecesOf(["// see ", "url", "!"], line), [
    [comment("// see ", false)],
    [comment("u", false), comment("rl", true)],
    [comment("!", true)],
  ]);
});
