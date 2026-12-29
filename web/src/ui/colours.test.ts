import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";

const src = new URL("../", import.meta.url);
const stylesheets = (readdirSync(src, { recursive: true }) as string[]).filter((path) => path.endsWith(".css"));

const literal =
  /#[0-9a-f]{3,8}\b|\b(?:rgba?|hsla?|hwb|lab|lch|oklab|oklch|color)\((?!from var\()|\b(?:white|black|gray|grey|red|green|blue|yellow|orange|purple)\b(?!-)/gi;

test("stylesheets take every colour from the theme", () => {
  assert.ok(stylesheets.length > 0);
  for (const path of stylesheets) {
    const css = readFileSync(new URL(path, src), "utf8").replace(/\/\*[\s\S]*?\*\//g, "");
    assert.deepEqual(css.match(literal) ?? [], [], path);
  }
});
