import lock from "./grammars.lock.json";

declare const brand: unique symbol;

/** A language with a grammar, by its name in the lock (nix/grammars.nix). */
export type LanguageName = string & { readonly [brand]: "LanguageName" };

/** Where a grammar's file is under the grammars URL, as the lock gives it. */
export type GrammarPath = string & { readonly [brand]: "GrammarPath" };

/** A language's parser and queries. Only some have a locals or a tags
    query, which names are resolved with. */
export type Grammar = {
  name: LanguageName;
  wasm: GrammarPath;
  highlights: GrammarPath;
  locals: GrammarPath | undefined;
  tags: GrammarPath | undefined;
};

type Entry = {
  extensions: string[];
  names: string[];
  interpreters: string[];
  wasm: string;
  highlights: string;
  locals?: string;
  tags?: string;
};

/** Patterns for whole file names, in the lock's order; the first match wins. */
const byName: [RegExp, Grammar][] = [];
const byExtension = new Map<string, Grammar>();
const byInterpreter = new Map<string, Grammar>();
for (const [name, e] of Object.entries(lock as Record<string, Entry>)) {
  const g: Grammar = {
    name: name as LanguageName,
    wasm: e.wasm as GrammarPath,
    highlights: e.highlights as GrammarPath,
    locals: e.locals as GrammarPath | undefined,
    tags: e.tags as GrammarPath | undefined,
  };
  for (const n of e.names) byName.push([new RegExp(`^(?:${n})$`), g]);
  for (const x of e.extensions) byExtension.set(x, g);
  for (const i of e.interpreters) byInterpreter.set(i, g);
}

/** What a file's path says about its language: a grammar; that only its
    #! line can tell (a file without an extension); or none. */
export type ByPath = { kind: "grammar"; grammar: Grammar } | { kind: "shebang" } | { kind: "none" };

const basename = (path: string) => path.slice(path.lastIndexOf("/") + 1);

/** By the file's name (a pattern such as Dockerfile(\..+)?), then its
    extension. A leading dot doesn't start an extension: .bashrc goes by its
    name. */
export function byPath(path: string): ByPath {
  const name = basename(path);
  const named = byName.find(([pattern]) => pattern.test(name));
  if (named) return { kind: "grammar", grammar: named[1] };
  const dot = name.lastIndexOf(".");
  if (dot <= 0) return { kind: "shebang" };
  const g = byExtension.get(name.slice(dot + 1).toLowerCase());
  return g ? { kind: "grammar", grammar: g } : { kind: "none" };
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
