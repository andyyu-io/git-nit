import { Language, Parser, Query } from "web-tree-sitter";
import runtimeUrl from "web-tree-sitter/web-tree-sitter.wasm?url";
import type * as A from "./api";
import { byPath, byShebang, type Grammar, type LanguageName } from "./filetype";
import { grammarUrl, type CaptureName, type Highlights, type Request, type Response, type Run, type Url } from "./highlight";

/** Files longer than this, in UTF-16 units, aren't highlighted. */
const maxLength = 1_000_000;

const ready = Parser.init({ locateFile: () => runtimeUrl });

type Loaded = { language: Language; query: Query };
const loaded = new Map<LanguageName, Promise<Loaded>>();

async function fetchText(url: Url): Promise<string> {
  const r = await fetch(url);
  if (!r.ok) throw new Error(`${url}: ${r.status}`);
  return r.text();
}

async function load(g: Grammar): Promise<Loaded> {
  await ready;
  const [language, source] = await Promise.all([Language.load(grammarUrl(g.wasm)), fetchText(grammarUrl(g.highlights))]);
  return { language, query: new Query(language, source) };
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

const blobText = (blob: A.BlobId) => fetchText(new URL(`/api/blobs/${blob}`, self.location.origin).href as Url);

/** The captures of a file as runs on each line. Where captures nest, the
    innermost wins; where two capture the same node, the first pattern does. */
function highlight(l: Loaded, text: string): Highlights {
  const parser = new Parser();
  parser.setLanguage(l.language);
  const tree = parser.parse(text);
  if (!tree) throw new Error("the parser gave no tree");
  const owner = new Int32Array(text.length).fill(-1);
  const ownerSize = new Int32Array(text.length);
  const names: CaptureName[] = [];
  const nameIds = new Map<CaptureName, number>();
  for (const c of l.query.captures(tree.rootNode)) {
    let id = nameIds.get(c.name);
    if (id === undefined) {
      id = names.length;
      names.push(c.name);
      nameIds.set(c.name, id);
    }
    const start = c.node.startIndex;
    const end = Math.min(c.node.endIndex, text.length);
    const size = end - start;
    for (let i = start; i < end; i++) {
      if (owner[i] === -1 || size < ownerSize[i]!) {
        owner[i] = id;
        ownerSize[i] = size;
      }
    }
  }
  tree.delete();
  parser.delete();
  const lines: Run[][] = [];
  let lineStart = 0;
  let runs: Run[] = [];
  for (let i = 0; i <= text.length; i++) {
    if (i === text.length || text[i] === "\n") {
      lines.push(runs);
      runs = [];
      lineStart = i + 1;
      continue;
    }
    const id = owner[i]!;
    if (id === -1) continue;
    const col = i - lineStart;
    const last = runs[runs.length - 1];
    if (last && last[2] === id && last[1] === col) last[1] = col + 1;
    else runs.push([col, col + 1, id]);
  }
  return { names, lines };
}

function firstLine(text: string): string {
  const end = text.indexOf("\n");
  return end < 0 ? text : text.slice(0, end);
}

async function respond({ id, version }: Request): Promise<Response> {
  const found = byPath(version.path);
  if (found.kind === "none") return { id, kind: "plain", reason: "no-grammar" };
  const text = await blobText(version.blob);
  const g = found.kind === "grammar" ? found.grammar : byShebang(firstLine(text));
  if (!g) return { id, kind: "plain", reason: "no-grammar" };
  if (text.length > maxLength) return { id, kind: "plain", reason: "too-long" };
  return { id, kind: "done", highlights: highlight(await grammar(g), text) };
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
