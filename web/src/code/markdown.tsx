import { createMemo, createUniqueId } from "solid-js";
import { micromark } from "micromark";
import { gfm, gfmHtml } from "micromark-extension-gfm";
import { codeLines, fenceLanguage } from "./fences";
import { highlightCode } from "../highlight/highlight";
import type { Piece } from "./pieces";
import "./markdown.css";

/** Markdown with GitHub's extensions. Raw HTML in the source is shown as text, as micromark does by default. */
export function Markdown(props: { source: string }) {
  const prefix = `md${createUniqueId()}-`;
  const nodes = createMemo(() => render(props.source, prefix));
  return <div class="markdown">{nodes()}</div>;
}

/** A block of code as Markdown draws one, coloured when a grammar has its language's name. */
export function CodeBlock(props: { text: string; language: string }) {
  const code = createMemo(() => {
    const element = document.createElement("code");
    element.textContent = props.text;
    highlightBlock(element, props.language);
    return element;
  });
  return (
    <div class="markdown">
      <pre>{code()}</pre>
    </div>
  );
}

/** `prefix` keeps each one's footnote ids apart from the others' on the page. */
function render(source: string, prefix: string): Node[] {
  const t = document.createElement("template");
  t.innerHTML = micromark(source, { extensions: [gfm()], htmlExtensions: [gfmHtml({ clobberPrefix: prefix })] });
  for (const a of t.content.querySelectorAll("a[href]")) {
    const href = a.getAttribute("href");
    if (href === "") a.removeAttribute("href");
    if (href === "" || href?.startsWith("#")) continue;
    a.setAttribute("target", "_blank");
    a.setAttribute("rel", "noopener noreferrer");
  }
  for (const img of t.content.querySelectorAll("img")) img.replaceWith(imageLink(img));
  for (const code of t.content.querySelectorAll("pre > code")) {
    const language = fenceLanguage(code.classList);
    if (language !== undefined) highlightBlock(code, language);
  }
  return Array.from(t.content.childNodes);
}

/** Colours a block in its language when a grammar has its name. Its
    text shows plain until the highlighter answers, and the colours change no
    text, so nothing moves. */
function highlightBlock(code: Element, language: string) {
  const text = code.textContent;
  void highlightCode(text, language).then((h) => {
    if (h) code.replaceChildren(...drawLines(codeLines(text, h)));
  });
}

function drawLines(lines: Piece[][]): Node[] {
  return lines.flatMap((line, i) => [...(i === 0 ? [] : [document.createTextNode("\n")]), ...line.map(drawPiece)]);
}

function drawPiece(p: Piece): Node {
  if (p.class === undefined) return document.createTextNode(p.text);
  const span = document.createElement("span");
  span.className = p.class;
  span.textContent = p.text;
  return span;
}

/** An image as a link to it, so that reading a review fetches nothing from elsewhere. */
function imageLink(img: HTMLImageElement): Node {
  const src = img.getAttribute("src");
  if (src === null) throw new Error("micromark wrote an img without a src");
  if (src === "") return document.createTextNode(img.alt);
  const a = document.createElement("a");
  a.href = src;
  a.target = "_blank";
  a.rel = "noopener noreferrer";
  a.textContent = img.alt || src;
  return a;
}
