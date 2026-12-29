import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import * as A from "../api.ts";

const css = readFileSync(new URL("./themes.css", import.meta.url), "utf8");

const kinds: Record<A.BuiltinTheme["kind"], true> = {
  Github_light: true,
  Github_dark: true,
  Solarized_light: true,
  Solarized_dark: true,
};
const names = (Object.keys(kinds) as A.BuiltinTheme["kind"][]).map(
  (kind) => A.writeBuiltinTheme({ kind }) as string,
);

const colourKinds: Record<A.ThemeColour["kind"], true> = {
  Text: true,
  Text_muted: true,
  Background: true,
  Background_muted: true,
  Quote_background: true,
  Border: true,
  Border_muted: true,
  Accent: true,
  Branch_background: true,
  Success: true,
  Primary_button: true,
  Attention: true,
  Done: true,
  Danger: true,
  Badge_open: true,
  Badge_approved: true,
  Badge_closed: true,
  Active_tab: true,
  Added_line: true,
  Added_line_number: true,
  Added_word: true,
  Deleted_line: true,
  Deleted_line_number: true,
  Deleted_word: true,
  Hunk_header_background: true,
  Hunk_header_text: true,
  App_bar_background: true,
  Highlighted_line: true,
  Syntax_keyword: true,
  Syntax_string: true,
  Syntax_comment: true,
  Syntax_function: true,
  Syntax_constant: true,
  Syntax_type: true,
  Syntax_tag: true,
};
const colours = (Object.keys(colourKinds) as A.ThemeColour["kind"][]).map(
  (kind) => `--${A.writeThemeColour({ kind } as A.ThemeColour)}`,
);

function variables(theme: string): string[] {
  const block = css.match(new RegExp(`\\[data-theme="${theme}"\\] \\{([^}]*)\\}`))?.[1];
  assert.ok(block, `themes.css has no ${theme}`);
  return [...block.matchAll(/(--[\w-]+|color-scheme):/g)].map((m) => m[1]!).sort();
}

test("every theme sets the colours git config can override, and no others", () => {
  const expected = [...colours, "color-scheme"].sort();
  for (const name of names) assert.deepEqual(variables(name), expected, name);
});
