import { micromark, type Options } from "micromark";
import { gfm, gfmHtml } from "micromark-extension-gfm";

type HtmlExtension = NonNullable<Options["htmlExtensions"]>[number];

/** Part of some raw HTML as it is drawn. `html`, `src` and `alt` are escaped,
    for text and for a quoted attribute alike. */
type Piece = { kind: "text"; html: string } | { kind: "image"; src: string; alt: string };

/** Tags that are dropped for the text in them. */
const inline = new Set(
  "b code del em font i ins kbd picture small source span strike strong sub sup u".split(" "),
);

/** Tags that are dropped too, but keep the text before them apart from the text after. */
const block = new Set(
  (
    "article blockquote br center dd details div dl dt figcaption figure h1 h2 h3 h4 h5 h6 hr li ol p section " +
    "summary table tbody td tfoot th thead tr ul"
  ).split(" "),
);

/** A comment, which ends with the HTML if nothing else ends it, or a tag: its name and its attributes. */
const markup = /<!--(?:-?>|[^]*?(?:-->|$))|<\/?([a-z][a-z\d-]*)(?![a-z\d-])((?:[^"'<>]|"[^"]*"|'[^']*')*)>/gi;

const attribute = /([^\s"'<>/=]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'<>=`]+)))?/g;

const escapeMarkup = (s: string) => s.replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");

/** HTML's text, escaped but for its character references, which can't make a tag. */
const text = (html: string) =>
  escapeMarkup(html.replace(/&(?!(?:#\d{1,7}|#x[\da-f]{1,6}|[a-z][a-z\d]*);)/gi, "&amp;"));

/** HTML escaped to be read as it was written. */
const verbatim = (html: string) => escapeMarkup(html.replace(/&/g, "&amp;"));

function valueOf(name: string, attributes: string): string {
  for (const [, key, double, single, bare] of attributes.matchAll(attribute))
    if (key!.toLowerCase() === name) return (double ?? single ?? bare ?? "").trim();
  return "";
}

/** An image, without its address unless that is on the web. */
function image(attributes: string): Piece {
  const src = valueOf("src", attributes);
  return {
    kind: "image",
    src: /^https?:\/\//i.test(src) ? text(src) : "",
    alt: text(valueOf("alt", attributes)),
  };
}

function tagPiece(source: string, name: string, attributes: string): Piece {
  if (name === "img") return image(attributes);
  if (inline.has(name)) return { kind: "text", html: "" };
  if (block.has(name)) return { kind: "text", html: "\n" };
  return { kind: "text", html: verbatim(source) };
}

/** Raw HTML without its comments and plain tags. A tag that isn't one of those stays as text. */
function pieces(html: string): Piece[] {
  const found: Piece[] = [];
  let at = 0;
  for (const m of html.matchAll(markup)) {
    found.push({ kind: "text", html: text(html.slice(at, m.index)) });
    if (m[1] !== undefined) found.push(tagPiece(m[0], m[1].toLowerCase(), m[2]!));
    at = m.index + m[0].length;
  }
  return [...found, { kind: "text", html: text(html.slice(at)) }];
}

const isBlank = (p: Piece) => p.kind === "text" && p.html.trim() === "";

type Compiler = ThisParameterType<NonNullable<NonNullable<HtmlExtension["exit"]>["htmlText"]>>;

/** Writes the pieces. In an image's description micromark leaves out what is
    written with `tag`, and the rest is still escaped. */
function draw(out: Compiler, drawn: Piece[]) {
  for (const p of drawn) {
    switch (p.kind) {
      case "text":
        out.raw(p.html);
        break;
      case "image":
        out.tag(`<img src="${p.src}" alt="`);
        out.raw(p.alt);
        out.tag('">');
        break;
    }
  }
}

/** Collects raw HTML as it was written, then draws its pieces. */
const rawHtml: HtmlExtension = {
  enter: {
    htmlFlow() {
      this.lineEndingIfNeeded();
      this.buffer();
    },
    htmlText() {
      this.buffer();
    },
  },
  exit: {
    htmlFlowData(token) {
      this.raw(this.sliceSerialize(token));
    },
    htmlTextData(token) {
      this.raw(this.sliceSerialize(token));
    },
    htmlFlow() {
      const drawn = pieces(this.resume());
      if (drawn.every(isBlank)) return;
      this.tag("<p>");
      draw(this, drawn);
      this.tag("</p>");
    },
    htmlText() {
      draw(this, pieces(this.resume()));
    },
  },
};

/** Markdown with GitHub's extensions as HTML that is safe to draw: none of the
    source's own HTML is in it, but the text of that is. `prefix` keeps its
    footnotes' ids apart from others' on the page. */
export const toHtml = (source: string, prefix: string): string =>
  micromark(source, { extensions: [gfm()], htmlExtensions: [gfmHtml({ clobberPrefix: prefix }), rawHtml] });
