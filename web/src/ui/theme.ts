import * as A from "../api";
import * as client from "../lib/client";

/** Draws the page in the theme git config chose for the system's light or dark
    setting, and again when that setting changes. */
export async function start(): Promise<void> {
  const themes = await client.themes();
  const dark = window.matchMedia("(prefers-color-scheme: dark)");
  const apply = () => {
    document.documentElement.dataset.theme = A.writeTheme(dark.matches ? themes.dark : themes.light);
  };
  apply();
  dark.addEventListener("change", apply);
}
