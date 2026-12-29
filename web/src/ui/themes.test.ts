import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import * as A from "../api.ts";

const css = readFileSync(new URL("./themes.css", import.meta.url), "utf8");

const kinds: Record<A.Theme["kind"], true> = {
  Github_light: true,
  Github_dark: true,
  Solarized_light: true,
  Solarized_dark: true,
};
const names = (Object.keys(kinds) as A.Theme["kind"][]).map((kind) => A.writeTheme({ kind }) as string);

function variables(theme: string): string[] {
  const block = css.match(new RegExp(`\\[data-theme="${theme}"\\] \\{([^}]*)\\}`))?.[1];
  assert.ok(block, `themes.css has no ${theme}`);
  return [...block.matchAll(/(--[\w-]+|color-scheme):/g)].map((m) => m[1]!).sort();
}

test("every theme sets the same variables", () => {
  const [first, ...rest] = names;
  const expected = variables(first!);
  assert.ok(expected.includes("--text") && expected.includes("--syntax-keyword") && expected.includes("color-scheme"));
  for (const name of rest) assert.deepEqual(variables(name), expected, name);
});
