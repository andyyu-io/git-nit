import { createMemo, createUniqueId } from "solid-js";
import { micromark } from "micromark";
import { gfm, gfmHtml } from "micromark-extension-gfm";
import "./markdown.css";

/** Markdown with GitHub's extensions. Raw HTML in the source is shown as text, as micromark does by default. */
export function Markdown(props: { source: string }) {
  const prefix = `md${createUniqueId()}-`;
  const nodes = createMemo(() => render(props.source, prefix));
  return <div class="markdown">{nodes()}</div>;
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
  return Array.from(t.content.childNodes);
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
