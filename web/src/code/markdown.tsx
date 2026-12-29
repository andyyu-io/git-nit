import { createMemo, createUniqueId, onCleanup } from "solid-js";
import { micromark } from "micromark";
import { gfm, gfmHtml } from "micromark-extension-gfm";
import { drawCode } from "./draw-code";
import { fenceLanguage } from "./fences";
import { highlightCode } from "../highlight/highlight";
import * as client from "../lib/client";
import { fileNamed, isUrl } from "../lib/destination";
import { createSlugs } from "../lib/slugs";
import type { Spot } from "./names";
import { idPrefix, safeHtml } from "./safe-html";
import { fileLink } from "./text-links";
import { CopyButton } from "../ui/ui";
import "./markdown.css";

/** The markdown file that a text is, which its links and images start from. */
type From = Pick<Spot, "commit" | "path">;

/** Markdown with GitHub's extensions. A file's raw HTML and the repository's
    images are drawn; in any other text, HTML is shown as text and images are links. */
export function Markdown(props: { source: string; from?: From }) {
  const prefix = `md${createUniqueId()}-`;
  const nodes = createMemo(() => (props.from ? renderFile(props.source, props.from) : renderText(props.source, prefix)));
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
function renderText(source: string, prefix: string): Node[] {
  const t = document.createElement("template");
  t.innerHTML = micromark(source, { extensions: [gfm()], htmlExtensions: [gfmHtml({ clobberPrefix: prefix })] });
  return finish(t, undefined);
}

function renderFile(source: string, from: From): Node[] {
  const html = micromark(source, {
    allowDangerousHtml: true,
    extensions: [gfm()],
    htmlExtensions: [gfmHtml({ clobberPrefix: "" })],
  });
  const t = safeHtml(html);
  const slug = createSlugs();
  for (const h of t.content.querySelectorAll("h1, h2, h3, h4, h5, h6")) h.id ||= idPrefix + slug(h.textContent);
  return finish(t, from);
}

function finish(t: HTMLTemplateElement, from: From | undefined): Node[] {
  for (const img of t.content.querySelectorAll("img")) img.replaceWith(image(img, from));
  for (const a of t.content.querySelectorAll("a[href]")) aim(a, from);
  for (const code of t.content.querySelectorAll("pre > code")) {
    const language = fenceLanguage(code.classList);
    if (language !== undefined) highlightBlock(code, language);
    addCopyButton(code.parentElement!, code.textContent.replace(/\n$/, ""));
  }
  return Array.from(t.content.childNodes);
}

/** Points a link where it goes: to the page of a file that `from` names, or
    out to the web in a new tab. A path that names no file is only text. */
function aim(a: Element, from: From | undefined) {
  const href = a.getAttribute("href")!;
  if (href.startsWith("#")) {
    a.setAttribute("noscroll", "");
    return;
  }
  const to = from && fileLink(href, from);
  if (to) a.setAttribute("href", to.href);
  else if (href === "" || (from && !isUrl(href))) a.replaceWith(...a.childNodes);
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

function image(img: HTMLImageElement, from: From | undefined): Node {
  const named = from && fileNamed(img.getAttribute("src") ?? "", from.path);
  return named ? repositoryImage(img, from.commit, named.path) : imageLink(img);
}

/** An image of the repository, which shows once it is read, or as its text if it can't be. */
function repositoryImage(img: HTMLImageElement, commit: From["commit"], path: string): Node {
  const drawn = document.importNode(img);
  drawn.removeAttribute("src");
  let url: string | undefined;
  let gone = false;
  onCleanup(() => {
    gone = true;
    if (url !== undefined) URL.revokeObjectURL(url);
  });
  const load = async () => {
    const bytes = await client.blobBytes((await client.file(commit, path)).blob);
    if (gone) return;
    /** Browsers tell the other formats by their contents. */
    url = URL.createObjectURL(/\.svg$/i.test(path) ? new Blob([bytes], { type: "image/svg+xml" }) : bytes);
    drawn.src = url;
  };
  load().catch((e) => {
    console.warn("couldn't read the image", path, e);
    drawn.replaceWith(img.alt || path);
  });
  return drawn;
}

/** An image as a link to it, or as its text inside another link, so that reading a review fetches nothing from elsewhere. */
function imageLink(img: HTMLImageElement): Node {
  const src = img.getAttribute("src");
  if (!src) return document.createTextNode(img.alt);
  if (img.closest("a")) return document.createTextNode(img.alt || src);
  const a = document.createElement("a");
  a.href = src;
  a.textContent = img.alt || src;
  return a;
}
