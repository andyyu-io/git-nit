import lock from "./grammars.lock.json";

declare const brand: unique symbol;

/** A language with a grammar, by its name in the lock (nix/grammars.nix). */
export type LanguageName = string & { readonly [brand]: "LanguageName" };

/** Where a grammar's file is under the grammars URL, as the lock gives it. */
export type GrammarPath = string & { readonly [brand]: "GrammarPath" };

export type Grammar = { name: LanguageName; wasm: GrammarPath; highlights: GrammarPath };

type Entry = {
  extensions: string[];
  filenames: string[];
  interpreters: string[];
  wasm: string;
  highlights: string;
};

const byFilename = new Map<string, Grammar>();
const byExtension = new Map<string, Grammar>();
const byInterpreter = new Map<string, Grammar>();
for (const [name, e] of Object.entries(lock as Record<string, Entry>)) {
  const g: Grammar = { name: name as LanguageName, wasm: e.wasm as GrammarPath, highlights: e.highlights as GrammarPath };
  for (const f of e.filenames) byFilename.set(f, g);
  for (const x of e.extensions) byExtension.set(x, g);
  for (const i of e.interpreters) byInterpreter.set(i, g);
}

/** What a file's path says about its language: a grammar; that only its
    #! line can tell (a file without an extension); or none. */
export type ByPath = { kind: "grammar"; grammar: Grammar } | { kind: "shebang" } | { kind: "none" };

const basename = (path: string) => path.slice(path.lastIndexOf("/") + 1);

/** By the file's exact name, then its extension. A leading dot doesn't start
    an extension: .bashrc goes by its name. */
export function byPath(path: string): ByPath {
  const name = basename(path);
  const named = byFilename.get(name);
  if (named) return { kind: "grammar", grammar: named };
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
