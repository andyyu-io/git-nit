import type * as A from "../api";
import { blobText } from "../lib/blobs";
import { byLanguageName, byPath, byShebang, type Grammar, type GrammarPath } from "../lib/filetype";
import { memo } from "../lib/memo";

declare const brand: unique symbol;

/** An absolute URL. */
export type Url = string & { readonly [brand]: "Url" };

/** Where the grammars are served from (nix/grammars.nix, published by CI). */
const grammarsUrl = (import.meta.env.VITE_GRAMMARS_URL ?? "https://git-nit.andyyu.io/grammars") as Url;

export const grammarUrl = (path: GrammarPath): Url => `${grammarsUrl}/${path}` as Url;

/** A capture's name in a highlights query, such as function.builtin. */
export type CaptureName = string;

/** A run of a line, in UTF-16 units: [start, end) and an index into names. */
export type Run = [start: number, end: number, capture: number];

/** A file's captures as runs on each line (0-based). */
export type Highlights = { names: CaptureName[]; lines: Run[][] };

export type RequestId = number;

/** Highlight a text in a language, and the languages injected into it. */
export type Request = { id: RequestId; grammar: Grammar; text: string };

export type Response =
  | { id: RequestId; kind: "done"; highlights: Highlights }
  | { id: RequestId; kind: "plain"; reason: "too-long" }
  | { id: RequestId; kind: "failed"; error: string };

let worker: Worker | undefined;
let nextId: RequestId = 0;
const pending = new Map<RequestId, (h: Highlights | undefined) => void>();

function start(): Worker {
  const w = new Worker(new URL("./highlight-worker.ts", import.meta.url), { type: "module" });
  w.onmessage = (e: MessageEvent<Response>) => {
    const r = e.data;
    const resolve = pending.get(r.id);
    pending.delete(r.id);
    switch (r.kind) {
      case "done":
        return resolve?.(r.highlights);
      case "plain":
        return resolve?.(undefined);
      case "failed":
        console.warn("highlighting failed", r.error);
        return resolve?.(undefined);
    }
  };
  return w;
}

function request(grammar: Grammar, text: string): Promise<Highlights | undefined> {
  worker ??= start();
  const w = worker;
  const id = nextId++;
  return new Promise<Highlights | undefined>((resolve) => {
    pending.set(id, resolve);
    const req: Request = { id, grammar, text };
    w.postMessage(req);
  });
}

function firstLine(text: string): string {
  const end = text.indexOf("\n");
  return end < 0 ? text : text.slice(0, end);
}

/** A file's language, by its path, its #! line when the path can't tell, or
    what .gitattributes gives it when neither can. */
function fileGrammar(v: A.FileVersion, text: string): Grammar | undefined {
  const found = byPath(v.path, v.language);
  switch (found.kind) {
    case "grammar":
      return found.grammar;
    case "shebang":
      return byShebang(firstLine(text)) ?? found.otherwise;
    case "none":
      return undefined;
  }
}

const readHighlights = memo(
  (v: A.FileVersion) => `${v.blob} ${v.language ?? ""}`,
  async (v) => {
    const text = await blobText(v.blob);
    const g = fileGrammar(v, text);
    return g && request(g, text);
  },
);

/** The highlights of a file version, or undefined when it has no grammar or
    highlighting failed. Kept by blob, which never changes, and the
    language .gitattributes gives it. A path that can't
    have a grammar isn't fetched. */
export async function highlights(v: A.FileVersion): Promise<Highlights | undefined> {
  if (byPath(v.path, v.language).kind === "none") return undefined;
  try {
    return await readHighlights(v);
  } catch (e) {
    console.warn("no text to highlight", v.blob, e);
    return undefined;
  }
}

/** The texts highlightCode was last asked for, per grammar, the least recently first. */
const codeCache = new Map<Grammar, Map<string, Promise<Highlights | undefined>>>();
const codeCacheSize = 100;

/** The highlights of a text in a language as people name it, such as a
    code fence's info string (ocaml, ts, sh), with the languages injected into
    it; undefined when no grammar has that name or highlighting failed. For
    code in a comment, or a comment being written: cached by grammar and text,
    the last hundred texts of each, so a comment drawn again isn't highlighted
    again. */
export function highlightCode(text: string, language: string): Promise<Highlights | undefined> {
  const g = byLanguageName(language);
  if (!g) return Promise.resolve(undefined);
  let texts = codeCache.get(g);
  if (!texts) {
    texts = new Map();
    codeCache.set(g, texts);
  }
  const h = texts.get(text) ?? request(g, text);
  texts.delete(text);
  texts.set(text, h);
  if (texts.size > codeCacheSize) texts.delete(texts.keys().next().value!);
  return h;
}
