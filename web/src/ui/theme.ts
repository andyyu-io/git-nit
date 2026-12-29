import * as A from "../api";
import * as client from "../lib/client";

function draw(theme: A.Theme) {
  const root = document.documentElement;
  root.dataset.theme = A.writeBuiltinTheme(theme.base);
  root.style.cssText = theme.overrides
    .map(({ name, colour }) => `--${A.writeThemeColour(name)}: ${colour};`)
    .join(" ");
}

/** Draws the page in the theme git config chose for the system's light or dark
    setting, and again when that setting changes. */
export async function start(): Promise<void> {
  const themes = await client.themes();
  const dark = window.matchMedia("(prefers-color-scheme: dark)");
  const apply = () => draw(dark.matches ? themes.dark : themes.light);
  apply();
  dark.addEventListener("change", apply);
}
