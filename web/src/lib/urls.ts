/** A stretch of a text, which is a URL or what is between them. */
export type Stretch = { text: string; isUrl: boolean };

const candidate = /\bhttps?:\/\/[^\s<>"'`|\\{}]+/g;
const hasHost = /^https?:\/\/(?:[\p{L}\p{N}_-]+(?:\.[\p{L}\p{N}_-]+)*|\[[\da-f:.]+\])(?::\d+)?(?:[/?#]|$)/iu;

const openerOf = new Map([
  [")", "("],
  ["]", "["],
]);

/** Up to the first bracket closed that wasn't opened in it, as in `[text](url)`. */
function balanced(s: string): string {
  const open: string[] = [];
  for (let i = 0; i < s.length; i++) {
    const c = s[i]!;
    if (c === "(" || c === "[") open.push(c);
    const opener = openerOf.get(c);
    if (opener !== undefined && open.pop() !== opener) return s.slice(0, i);
  }
  return s;
}

/** The URL a text starts with, without the punctuation of the sentence around
    it. Nothing for a template, such as `https://${host}/` or `http://%s`. */
function urlAtStart(s: string, next: string | undefined): string | undefined {
  const inside = balanced(s);
  if (inside === s && next === "{") return undefined;
  const url = inside.replace(/[.,;:!?*~]+$/, "");
  return hasHost.test(url) ? url : undefined;
}

/** Cuts a text where its web URLs begin and end. */
export function stretches(text: string): Stretch[] {
  const out: Stretch[] = [];
  let at = 0;
  candidate.lastIndex = 0;
  for (let m = candidate.exec(text); m; m = candidate.exec(text)) {
    const url = urlAtStart(m[0], text[candidate.lastIndex]);
    if (url === undefined) {
      candidate.lastIndex = m.index + "http://".length;
      continue;
    }
    if (m.index > at) out.push({ text: text.slice(at, m.index), isUrl: false });
    out.push({ text: url, isUrl: true });
    at = m.index + url.length;
    candidate.lastIndex = at;
  }
  if (at < text.length) out.push({ text: text.slice(at), isUrl: false });
  return out;
}
