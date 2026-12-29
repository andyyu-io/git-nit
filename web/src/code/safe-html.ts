import DOMPurify from "dompurify";

const tags = [
  ...["h1", "h2", "h3", "h4", "h5", "h6", "p", "div", "span", "section", "blockquote", "pre", "hr", "br", "wbr"],
  ...["ul", "ol", "li", "dl", "dt", "dd", "details", "summary", "figure", "figcaption"],
  ...["table", "caption", "thead", "tbody", "tfoot", "tr", "th", "td"],
  ...["a", "img", "input", "abbr", "b", "cite", "code", "del", "dfn", "em", "i", "ins", "kbd", "mark", "q", "s"],
  ...["samp", "small", "strike", "strong", "sub", "sup", "time", "tt", "u", "var", "ruby", "rt", "rp", "center"],
];

const attributes = [
  ...["href", "src", "alt", "title", "id", "name", "class", "lang", "dir", "open", "start", "value", "reversed"],
  ...["align", "valign", "width", "height", "colspan", "rowspan", "type", "checked", "disabled", "datetime"],
];

/** What the ids and names in a file's HTML start with, so that they can't be taken for the page's own. */
export const idPrefix = "user-content-";

/** The classes that the markdown renderer writes. Another could borrow the page's styles. */
const isOurs = (name: string) => /^(?:language-.*|footnotes|sr-only|data-footnote-backref)$/.test(name);

/** Reads a repository file's HTML without what could run, restyle the page or
    ask a server for something. Its images aren't loaded while they are in the template. */
export function safeHtml(html: string): HTMLTemplateElement {
  const t = document.createElement("template");
  t.innerHTML = DOMPurify.sanitize(html, {
    ALLOWED_TAGS: tags,
    ALLOWED_ATTR: attributes,
    ALLOW_DATA_ATTR: false,
    SANITIZE_NAMED_PROPS: true,
  });
  for (const input of t.content.querySelectorAll("input")) {
    if (input.type !== "checkbox") input.remove();
    else {
      input.removeAttribute("src");
      input.disabled = true;
    }
  }
  for (const e of t.content.querySelectorAll("[class]")) e.className = [...e.classList].filter(isOurs).join(" ");
  return t;
}
