import { createMemo, createUniqueId } from "solid-js";
import { micromark } from "micromark";
import { gfm, gfmHtml } from "micromark-extension-gfm";
import { drawCode } from "./draw-code";
import { fenceLanguage } from "./fences";
import { highlightCode } from "../highlight/highlight";
import { isUrl } from "../lib/destination";
import type { Spot } from "./names";
import { fileLink } from "./text-links";
import { CopyButton } from "../ui/ui";
import "./markdown.css";

/** The markdown file that a text is, which its links to other files start from. */
type From = Pick<Spot, "commit" | "path">;

/** Markdown with GitHub's extensions. Raw HTML in the source is shown as text, as micromark does by default. */
export function Markdown(props: { source: string; from?: From }) {
  const prefix = `md${createUniqueId()}-`;
  const nodes = createMemo(() => render(props.source, prefix, props.from));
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
      <div class="code-block">
        <pre>{code()}</pre>
        <CopyButton text={props.text} title="Copy the code" />
      </div>
    </div>
  );
}

/** `prefix` keeps each one's footnote ids apart from the others' on the page. */
function render(source: string, prefix: string, from: From | undefined): Node[] {
  const t = document.createElement("template");
  t.innerHTML = micromark(source, { extensions: [gfm()], htmlExtensions: [gfmHtml({ clobberPrefix: prefix })] });
  for (const img of t.content.querySelectorAll("img")) img.replaceWith(imageLink(img));
  for (const a of t.content.querySelectorAll("a[href]")) aim(a, from);
  for (const code of t.content.querySelectorAll("pre > code")) {
    const language = fenceLanguage(code.classList);
    if (language !== undefined) highlightBlock(code, language);
    addCopyButton(code.parentElement!, code.textContent.replace(/\n$/, ""));
  }
  return Array.from(t.content.childNodes);
}

/** Points a link where it goes: to the page of a file that `from` names, or
    out to the web in a new tab. A path that names no file goes nowhere. */
function aim(a: Element, from: From | undefined) {
  const href = a.getAttribute("href")!;
  if (href.startsWith("#")) return;
  const to = from && fileLink(href, from);
  if (to) a.setAttribute("href", to.href);
  else if (href === "" || (from && !isUrl(href))) a.removeAttribute("href");
  else {
    a.setAttribute("target", "_blank");
    a.setAttribute("rel", "noopener noreferrer");
  }
}

function addCopyButton(pre: Element, text: string) {
  const block = document.createElement("div");
  block.className = "code-block";
  pre.replaceWith(block);
  block.append(pre, (<CopyButton text={text} title="Copy the code" />) as Node);
}

/** Colours a block in its language when a grammar has its name. Its
    text shows plain until the highlighter answers, and the colours change no
    text, so nothing moves. */
function highlightBlock(code: Element, language: string) {
  const text = code.textContent;
  void highlightCode(text, language).then((h) => {
    if (h) code.replaceChildren(...drawCode(text, h));
  });
}

/** An image as a link to it, so that reading a review fetches nothing from elsewhere. */
function imageLink(img: HTMLImageElement): Node {
  const src = img.getAttribute("src");
  if (src === null) throw new Error("micromark wrote an img without a src");
  if (src === "") return document.createTextNode(img.alt);
  const a = document.createElement("a");
  a.href = src;
  a.textContent = img.alt || src;
  return a;
}
