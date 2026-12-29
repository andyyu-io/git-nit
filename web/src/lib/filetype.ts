import lock from "../grammars.lock.json" with { type: "json" };

declare const brand: unique symbol;

/** A language with a grammar, by its name in the lock (nix/grammars.nix). */
export type LanguageName = string & { readonly [brand]: "LanguageName" };

/** Where a grammar's file is under the grammars URL, as the lock gives it. */
export type GrammarPath = string & { readonly [brand]: "GrammarPath" };

/** Which pattern of a language's highlight queries counts where two capture
    the same node: the first or the last written. */
export type PatternPrecedence = "first" | "last";

/** injections: its injection queries, if it has any. */
export type Grammar = {
  name: LanguageName;
  wasm: GrammarPath;
  highlights: GrammarPath;
  injections: GrammarPath | undefined;
  patternPrecedence: PatternPrecedence;
};

type Entry = {
  extensions: string[];
  names: string[];
  interpreters: string[];
  aliases: string[];
  wasm: string;
  highlights: string;
  injections: string | null;
  pattern_precedence: string;
};

function patternPrecedence(name: string, p: string): PatternPrecedence {
  if (p === "first" || p === "last") return p;
  throw new Error(`${name}: pattern_precedence is ${p}, not first or last`);
}

/** Patterns for whole file names, in the lock's order; the first match wins. */
const byName: [RegExp, Grammar][] = [];
const byExtension = new Map<string, Grammar>();
const byInterpreter = new Map<string, Grammar>();
/** By each language's name and aliases, in lower case. */
const byNamed = new Map<string, Grammar>();
for (const [name, e] of Object.entries(lock as Record<string, Entry>)) {
  const g: Grammar = {
    name: name as LanguageName,
    wasm: e.wasm as GrammarPath,
    highlights: e.highlights as GrammarPath,
    injections: e.injections === null ? undefined : (e.injections as GrammarPath),
    patternPrecedence: patternPrecedence(name, e.pattern_precedence),
  };
  for (const n of e.names) byName.push([new RegExp(`^(?:${n})$`), g]);
  for (const x of e.extensions) byExtension.set(x, g);
  for (const i of e.interpreters) byInterpreter.set(i, g);
  for (const a of [name, ...e.aliases]) byNamed.set(a.toLowerCase(), g);
}

/** What a file's path says about its language: a grammar; that only its
    #! line can tell (a file without an extension), and the grammar if that
    doesn't; or none. */
export type ByPath =
  | { kind: "grammar"; grammar: Grammar }
  | { kind: "shebang"; otherwise: Grammar | undefined }
  | { kind: "none" };

const basename = (path: string) => path.slice(path.lastIndexOf("/") + 1);

/** By the file's name (a pattern such as Dockerfile(\..+)?), then its
    extension. A leading dot doesn't start an extension: .bashrc goes by its
    name. The language .gitattributes gives the file, if any, counts only where
    its path and its #! line say nothing. */
export function byPath(path: string, attribute?: string): ByPath {
  const name = basename(path);
  const named = byName.find(([pattern]) => pattern.test(name));
  if (named) return { kind: "grammar", grammar: named[1] };
  const given = attribute === undefined ? undefined : byLanguageName(attribute);
  const dot = name.lastIndexOf(".");
  if (dot <= 0) return { kind: "shebang", otherwise: given };
  const g = byExtension.get(name.slice(dot + 1).toLowerCase()) ?? given;
  return g ? { kind: "grammar", grammar: g } : { kind: "none" };
}

/** Whether a file is markdown, by its path. */
export function isMarkdown(path: string): boolean {
  const found = byPath(path);
  return found.kind === "grammar" && found.grammar.name === "markdown";
}

/** By the interpreter a #! line runs, through env if it's used, without a
    trailing version: #!/usr/bin/env -S python3.12 -u is python. */
export function byShebang(firstLine: string): Grammar | undefined {
  if (!firstLine.startsWith("#!")) return undefined;
  const words = firstLine.slice(2).trim().split(/\s+/);
  const command = basename(words[0] ?? "");
  const program =
    command === "env" ? words.slice(1).find((w) => !w.startsWith("-") && !w.includes("=")) : command;
  if (!program) return undefined;
  return byInterpreter.get(basename(program).replace(/[\d.]+$/, ""));
}

/** The language a person or a query names, such as a code fence's info string
    (ocaml, ts, sh) or an injection's language: by a grammar's name or one of
    its aliases, then its extensions, ignoring case. */
export function byLanguageName(name: string): Grammar | undefined {
  const key = name.toLowerCase();
  return byNamed.get(key) ?? byExtension.get(key);
}
