import type { Highlights } from "../highlight/highlight.ts";
import { pieces, type Piece } from "../code/pieces.ts";

const prefix = "language-";

/** A fenced block's language as its info string names it, from the class
    micromark gives its code (language-ocaml); undefined when it has none. */
export function fenceLanguage(classes: Iterable<string>): string | undefined {
  for (const c of classes) if (c.startsWith(prefix)) return c.slice(prefix.length);
  return undefined;
}

/** A block's lines, each cut into pieces by its runs. */
export function codeLines(text: string, h: Highlights): Piece[][] {
  return text.split("\n").map((line, i) => pieces(line, h.lines[i], h.names, undefined));
}
