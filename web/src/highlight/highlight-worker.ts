import { Language, Parser } from "web-tree-sitter";
import runtimeUrl from "web-tree-sitter/web-tree-sitter.wasm?url";
import type { Grammar, LanguageName } from "../lib/filetype";
import { grammarUrl, type Request, type Response, type Url } from "./highlight";
import { compile, highlightText, type Loaded } from "./highlighter";

/** Texts longer than this, in UTF-16 units, aren't highlighted. */
const maxLength = 1_000_000;

const ready = Parser.init({ locateFile: () => runtimeUrl });

const loaded = new Map<LanguageName, Promise<Loaded>>();

async function fetchText(url: Url): Promise<string> {
  const r = await fetch(url);
  if (!r.ok) throw new Error(`${url}: ${r.status}`);
  return r.text();
}

async function load(g: Grammar): Promise<Loaded> {
  await ready;
  const [language, highlights, injections] = await Promise.all([
    Language.load(grammarUrl(g.wasm)),
    fetchText(grammarUrl(g.highlights)),
    g.injections === undefined ? undefined : fetchText(grammarUrl(g.injections)),
  ]);
  return {
    language,
    highlights: compile(language, highlights).query,
    injections: injections === undefined ? undefined : compile(language, injections).query,
    patternPrecedence: g.patternPrecedence,
  };
}

/** Each grammar is loaded once; a failed load is forgotten, to be tried again. */
function grammar(g: Grammar): Promise<Loaded> {
  let l = loaded.get(g.name);
  if (!l) {
    l = load(g);
    l.catch(() => loaded.delete(g.name));
    loaded.set(g.name, l);
  }
  return l;
}

async function respond({ id, grammar: g, text }: Request): Promise<Response> {
  if (text.length > maxLength) return { id, kind: "plain", reason: "too-long" };
  return { id, kind: "done", highlights: await highlightText(text, g, grammar) };
}

self.onmessage = async (e: MessageEvent<Request>) => {
  let response: Response;
  try {
    response = await respond(e.data);
  } catch (err) {
    response = { id: e.data.id, kind: "failed", error: String(err) };
  }
  (self as unknown as Worker).postMessage(response);
};
