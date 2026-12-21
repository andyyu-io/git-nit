import { Language, Parser, Query, type Node } from "web-tree-sitter";
import runtimeUrl from "web-tree-sitter/web-tree-sitter.wasm?url";
import { byPath, byShebang, type Grammar, type LanguageName } from "./filetype";
import {
  grammarUrl,
  type CaptureName,
  type Highlights,
  type Request,
  type Response,
  type Run,
  type Syntax,
  type Url,
} from "./highlight";
import type { GrammarPath } from "./filetype";
import { resolve, type Captures, type Names, type Range, type Tags } from "./names";

/** Files longer than this, in UTF-16 units, aren't highlighted. */
const maxLength = 1_000_000;

const ready = Parser.init({ locateFile: () => runtimeUrl });

type Loaded = { language: Language; highlights: Query; locals: Query | undefined; tags: Query | undefined };
const loaded = new Map<LanguageName, Promise<Loaded>>();

async function fetchText(url: Url): Promise<string> {
  const r = await fetch(url);
  if (!r.ok) throw new Error(`${url}: ${r.status}`);
  return r.text();
}

/** A query a grammar may have, for resolving names. One that can't be fetched
    (the grammars are published after the page that names them is built) is
    done without, so the file is still highlighted. */
async function optionalSource(g: Grammar, path: GrammarPath | undefined): Promise<string | undefined> {
  if (path === undefined) return undefined;
  try {
    return await fetchText(grammarUrl(path));
  } catch (err) {
    console.warn("a query couldn't be fetched", g.name, path, err);
    return undefined;
  }
}

async function load(g: Grammar): Promise<Loaded> {
  await ready;
  const [language, highlights, locals, tags] = await Promise.all([
    Language.load(grammarUrl(g.wasm)),
    fetchText(grammarUrl(g.highlights)),
    optionalSource(g, g.locals),
    optionalSource(g, g.tags),
  ]);
  const optional = (source: string | undefined) => (source === undefined ? undefined : new Query(language, source));
  return { language, highlights: new Query(language, highlights), locals: optional(locals), tags: optional(tags) };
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

/** The captures of a file as runs on each line. Where captures nest, the
    innermost wins; where two capture the same node, the first pattern does. */
function highlight(query: Query, root: Node, text: string): Highlights {
  const owner = new Int32Array(text.length).fill(-1);
  const ownerSize = new Int32Array(text.length);
  const names: CaptureName[] = [];
  const nameIds = new Map<CaptureName, number>();
  for (const c of query.captures(root)) {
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

/** What a locals query captures: @local.scope, @local.definition and
    @local.reference, each perhaps with a kind after it (@local.definition.var). */
const rangeOf = (n: Node): Range => ({ start: n.startIndex, end: n.endIndex });

function localCaptures(query: Query, root: Node): Captures {
  const out: Captures = { scopes: [], definitions: [], references: [] };
  for (const c of query.captures(root)) {
    const range = rangeOf(c.node);
    switch (c.name.split(".").slice(0, 2).join(".")) {
      case "local.scope": {
        const isolated = c.setProperties?.["local.scope-inherits"] === "false";
        out.scopes.push({ ...range, inherits: isolated ? "isolated" : "inherits" });
        break;
      }
      case "local.definition":
        out.definitions.push(range);
        break;
      case "local.reference":
        out.references.push(range);
        break;
      default:
        throw new Error(`a locals query captures @${c.name}`);
    }
  }
  return out;
}

/** What a tags query matches: a @definition.function, @reference.call or the
    like, and with it the @name it goes by. Its other captures (@doc) aren't used. */
function tagCaptures(query: Query, root: Node): Tags {
  const out: Tags = { definitions: [], references: [] };
  for (const m of query.matches(root)) {
    const name = m.captures.find((c) => c.name === "name");
    if (!name) continue;
    for (const c of m.captures) {
      const kind = c.name.split(".")[0];
      if (kind === "definition") out.definitions.push(rangeOf(name.node));
      if (kind === "reference") out.references.push(rangeOf(name.node));
    }
  }
  return out;
}

const noLocals: Captures = { scopes: [], definitions: [], references: [] };
const noTags: Tags = { definitions: [], references: [] };

/** A file's names, if its language has either query to resolve them with. */
function names(l: Loaded, root: Node, text: string): Names | undefined {
  if (!l.locals && !l.tags) return undefined;
  return resolve(text, l.locals ? localCaptures(l.locals, root) : noLocals, l.tags ? tagCaptures(l.tags, root) : noTags);
}

function read(l: Loaded, text: string): Syntax {
  const parser = new Parser();
  parser.setLanguage(l.language);
  const tree = parser.parse(text);
  if (!tree) throw new Error("the parser gave no tree");
  try {
    return { highlights: highlight(l.highlights, tree.rootNode, text), names: names(l, tree.rootNode, text) };
  } finally {
    tree.delete();
    parser.delete();
  }
}

function firstLine(text: string): string {
  const end = text.indexOf("\n");
  return end < 0 ? text : text.slice(0, end);
}

async function respond({ id, path, text }: Request): Promise<Response> {
  const found = byPath(path);
  if (found.kind === "none") return { id, kind: "plain", reason: "no-grammar" };
  const g = found.kind === "grammar" ? found.grammar : byShebang(firstLine(text));
  if (!g) return { id, kind: "plain", reason: "no-grammar" };
  if (text.length > maxLength) return { id, kind: "plain", reason: "too-long" };
  return { id, kind: "done", syntax: read(await grammar(g), text) };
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
