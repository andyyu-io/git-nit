import type { Highlights } from "../highlight/highlight";
import { codeLines } from "./fences";
import type { Piece } from "./pieces";

/** A piece of a line, in a span with its capture's classes if it has one. */
function drawPiece(p: Piece): Node {
  if (p.class === undefined) return document.createTextNode(p.text);
  const span = document.createElement("span");
  span.className = p.class;
  span.textContent = p.text;
  return span;
}

/** A text's nodes, coloured where it has highlights. They change none of the text. */
export const drawCode = (text: string, h: Highlights | undefined): Node[] =>
  codeLines(text, h).flatMap((line, i) => [
    ...(i === 0 ? [] : [document.createTextNode("\n")]),
    ...line.map(drawPiece),
  ]);
