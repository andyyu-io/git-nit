import { Language, Parser, Query } from "web-tree-sitter";
import runtimeUrl from "web-tree-sitter/web-tree-sitter.wasm?url";
import type { Highlights, Request, Response } from "./highlight";

/** Files longer than this aren't highlighted. */
const maxLength = 1_000_000;

const ready = Parser.init({ locateFile: () => runtimeUrl });

type Grammar = { language: Language; query: Query };
const grammars = new Map<string, Promise<Grammar>>();

async function loadGrammar(wasm: string, highlights: string): Promise<Grammar> {
  await ready;
  const [language, source] = await Promise.all([
    Language.load(wasm),
    fetch(highlights).then((r) => {
      if (!r.ok) throw new Error(`${highlights}: ${r.status}`);
      return r.text();
    }),
  ]);
  return { language, query: new Query(language, source) };
}

function grammar(wasm: string, highlights: string): Promise<Grammar> {
  let g = grammars.get(wasm);
  if (!g) {
    g = loadGrammar(wasm, highlights);
    g.catch(() => grammars.delete(wasm));
    grammars.set(wasm, g);
  }
  return g;
}

async function blobText(blob: string): Promise<string> {
  const r = await fetch(new URL(`/api/blobs/${blob}`, self.location.origin));
  if (!r.ok) throw new Error(`blob ${blob}: ${r.status}`);
  return r.text();
}

/** The captures of a file as runs on each line. Where captures nest, the
    innermost wins; where two capture the same node, the first pattern does. */
function highlight(g: Grammar, text: string): Highlights {
  const parser = new Parser();
  parser.setLanguage(g.language);
  const tree = parser.parse(text);
  if (!tree) throw new Error("the parser gave no tree");
  const owner = new Int32Array(text.length).fill(-1);
  const ownerSize = new Int32Array(text.length);
  const names: string[] = [];
  const nameIds = new Map<string, number>();
  for (const c of g.query.captures(tree.rootNode)) {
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
  const lines: [number, number, number][][] = [];
  let lineStart = 0;
  let runs: [number, number, number][] = [];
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

self.onmessage = async (e: MessageEvent<Request>) => {
  const { id, blob, wasm, highlights } = e.data;
  let response: Response;
  try {
    const [g, text] = await Promise.all([grammar(wasm, highlights), blobText(blob)]);
    if (text.length > maxLength) response = { id, kind: "skipped" };
    else response = { id, kind: "done", highlights: highlight(g, text) };
  } catch (err) {
    response = { id, kind: "failed", error: String(err) };
  }
  (self as unknown as Worker).postMessage(response);
};
