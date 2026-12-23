import { Parser, Query, type Language, type Node, type Range, type Tree } from "web-tree-sitter";
import { byLanguageName, type Grammar, type PatternPrecedence } from "../lib/filetype.ts";
import type { Highlights } from "./highlight.ts";
import { clipRange, clipSpan, toHighlights, withoutChildren, type Extent, type Span } from "./layers.ts";

/* Highlights a text with its language's grammar and the grammars of the
   languages injected into it, following tree-sitter's conventions for
   injection queries. Apart from the worker, so it runs under node too. */

/** A grammar ready to parse with: its language, its queries, and which of
    its highlight patterns counts where two capture the same node. */
export type Loaded = {
  language: Language;
  highlights: Query;
  injections: Query | undefined;
  patternPrecedence: PatternPrecedence;
};

/** A pattern of a query disabled for a predicate in it that web-tree-sitter
    doesn't evaluate. web-tree-sitter evaluates eq?, match? and any-of? (with
    their not- and any- forms) and keeps is?, is-not? and set! as properties;
    any other predicate, such as Neovim's lua-match?, it leaves for the caller,
    and the pattern matches as if it held. Disabled, the pattern never
    matches: its highlights are lost rather than drawn wrong. */
export type Disabled = { pattern: number; predicate: string };

/** A query, with the patterns disabled in it. */
export type Compiled = { query: Query; disabled: Disabled[] };

/** Compiles a highlights or injections query, disabling each pattern with a
    predicate web-tree-sitter doesn't evaluate. */
export function compile(language: Language, source: string): Compiled {
  const query = new Query(language, source);
  const disabled: Disabled[] = [];
  for (let pattern = 0; pattern < query.patternCount(); pattern++) {
    const predicates = query.predicatesForPattern(pattern);
    if (predicates.length === 0) continue;
    query.disablePattern(pattern);
    for (const p of predicates) disabled.push({ pattern, predicate: p.operator });
  }
  return { query, disabled };
}

/** Loads a grammar named by an injection, once for each. */
export type Load = (g: Grammar) => Promise<Loaded>;

/** How deep injections nest: markdown, its inline content, HTML in it, the
    JavaScript of a script element. */
const maxDepth = 4;

/** A language injected into ranges of the text, as an injection query names it. */
type Injection = { language: string; ranges: Range[] };

const rangeOf = (n: Node): Range => ({
  startIndex: n.startIndex,
  endIndex: n.endIndex,
  startPosition: n.startPosition,
  endPosition: n.endPosition,
});

/** What an injection parses of a node: the whole node with
    injection.include-children, else the parts outside its named children.
    Named, as Neovim does, whose queries markdown's are: markdown's
    code_fence_content has the fence's punctuation as anonymous children. */
function contentRanges(n: Node, includeChildren: boolean): Range[] {
  return includeChildren ? [rangeOf(n)] : withoutChildren(rangeOf(n), n.namedChildren.map(rangeOf));
}

/** The injections a layer's tree asks for. Each match is one injection,
    except that with injection.combined all of a pattern's matches for one
    language are parsed together, as one document. */
function injections(query: Query, tree: Tree, text: string, extent: Extent): Injection[] {
  const separate: Injection[] = [];
  /** By pattern, then language. */
  const combined = new Map<number, Map<string, Injection>>();
  for (const m of query.matches(tree.rootNode)) {
    const props = m.setProperties ?? {};
    const named = m.captures.find((c) => c.name === "injection.language")?.node;
    const language = props["injection.language"] ?? (named ? text.slice(named.startIndex, named.endIndex) : undefined);
    if (!language) continue;
    const includeChildren = "injection.include-children" in props;
    const ranges = m.captures
      .filter((c) => c.name === "injection.content")
      .flatMap((c) => contentRanges(c.node, includeChildren))
      .flatMap((r) => clipRange(r, extent));
    if (ranges.length === 0) continue;
    if (!("injection.combined" in props)) {
      separate.push({ language, ranges: ranges.sort((a, b) => a.startIndex - b.startIndex) });
      continue;
    }
    let byLanguage = combined.get(m.patternIndex);
    if (!byLanguage) combined.set(m.patternIndex, (byLanguage = new Map()));
    const c = byLanguage.get(language);
    if (c) c.ranges.push(...ranges);
    else byLanguage.set(language, { language, ranges });
  }
  const joined = [...combined.values()].flatMap((byLanguage) => [...byLanguage.values()]);
  for (const c of joined) c.ranges.sort((a, b) => a.startIndex - b.startIndex);
  return [...separate, ...joined];
}

/** Whether a capture only serves a predicate, as a name starting with an
    underscore says by the query language's convention: it is never drawn. */
const isHelper = (name: string): boolean => name.startsWith("_");

type Context = { text: string; parser: Parser; load: Load; spans: Span[] };

/** Adds a layer's captures, then those of the languages injected into it. A
    language no grammar has stays as its parent layer draws it. */
async function layer(cx: Context, l: Loaded, tree: Tree, extent: Extent, depth: number): Promise<void> {
  for (const c of l.highlights.captures(tree.rootNode)) {
    if (isHelper(c.name)) continue;
    cx.spans.push(
      ...clipSpan(
        { start: c.node.startIndex, end: c.node.endIndex, name: c.name, depth, pattern: c.patternIndex,
          patternPrecedence: l.patternPrecedence,
        },
        extent,
      ),
    );
  }
  if (!l.injections || depth + 1 >= maxDepth) return;
  for (const inj of injections(l.injections, tree, cx.text, extent)) {
    const g = byLanguageName(inj.language);
    if (!g) continue;
    const inner = await cx.load(g);
    cx.parser.setLanguage(inner.language);
    const t = cx.parser.parse(cx.text, null, { includedRanges: inj.ranges });
    if (!t) throw new Error("the parser gave no tree");
    try {
      await layer(cx, inner, t, { kind: "ranges", ranges: inj.ranges }, depth + 1);
    } finally {
      t.delete();
    }
  }
}

/** The captures of a text in a language, and in the languages injected into
    it. load initializes web-tree-sitter (Parser.init) before it gives a grammar. */
export async function highlightText(text: string, g: Grammar, load: Load): Promise<Highlights> {
  const root = await load(g);
  const parser = new Parser();
  try {
    parser.setLanguage(root.language);
    const tree = parser.parse(text);
    if (!tree) throw new Error("the parser gave no tree");
    const cx: Context = { text, parser, load, spans: [] };
    try {
      await layer(cx, root, tree, { kind: "whole" }, 0);
    } finally {
      tree.delete();
    }
    return toHighlights(text, cx.spans);
  } finally {
    parser.delete();
  }
}
