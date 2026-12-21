/** Names resolved within one file: from a grammar's locals query, its scopes,
    the definitions in them and the references to those; from its tags query,
    the definitions and references that go by name alone. */

/** Part of a file's text, in UTF-16 units: [start, end). */
export type Range = { start: number; end: number };

/** A scope; a name not defined in one that doesn't inherit isn't looked for
    outside it (a Ruby method doesn't see the locals around it). */
export type Scope = Range & { inherits: "inherits" | "isolated" };

/** What a locals query captures in a file. */
export type Captures = { scopes: Scope[]; definitions: Range[]; references: Range[] };

/** What a tags query captures in a file: the names of its functions, classes,
    methods and the like, and of the references to them. These have no scopes:
    a reference is to a definition of its name anywhere in the file. */
export type Tags = { definitions: Range[]; references: Range[] };

/** A definition, by its index in a file's definitions. */
export type DefId = number;

/** Where a name is defined: its line (0-based) and columns in UTF-16 units. */
export type Def = { line: number; start: number; end: number };

/** A name on a line, [start, end) in UTF-16 units, and its definition; the
    definition's own name is a use of it. */
export type Use = [start: number, end: number, def: DefId];

/** A file's definitions, and the uses of them on each line (0-based), in order. */
export type Names = { defs: Def[]; lines: Use[][] };

export type Role = "definition" | "reference";

export function role(l: Names, line: number, [start, , def]: Use): Role {
  const d = l.defs[def];
  if (!d) throw new Error(`a use of definition ${def}, which the file doesn't have`);
  return d.line === line && d.start === start ? "definition" : "reference";
}

const byStart = (a: Range, b: Range) => a.start - b.start || b.end - a.end;

/** Without the ranges two patterns both captured. */
function distinct<T extends Range>(ranges: T[]): T[] {
  const sorted = [...ranges].sort(byStart);
  return sorted.filter((r, i) => i === 0 || r.start !== sorted[i - 1]!.start || r.end !== sorted[i - 1]!.end);
}

/** For each range, the scopes it is in, outermost first. Both in order of start. */
function enclosing(scopes: Scope[], ranges: Range[]): number[][] {
  const open: number[] = [];
  const closeUntilAround = (r: Range) => {
    while (open.length > 0 && scopes[open[open.length - 1]!]!.end < r.end) open.pop();
  };
  let next = 0;
  return ranges.map((r) => {
    for (; next < scopes.length && scopes[next]!.start <= r.start; next++) {
      closeUntilAround(scopes[next]!);
      open.push(next);
    }
    closeUntilAround(r);
    return [...open];
  });
}

/** The start of each line. */
function lineStarts(text: string): number[] {
  const starts = [0];
  for (let i = text.indexOf("\n"); i >= 0; i = text.indexOf("\n", i + 1)) starts.push(i + 1);
  return starts;
}

/** The line an offset is on. */
function lineAt(starts: number[], offset: number): number {
  let lo = 0;
  let hi = starts.length - 1;
  while (lo < hi) {
    const mid = (lo + hi + 1) >> 1;
    if (starts[mid]! <= offset) lo = mid;
    else hi = mid - 1;
  }
  return lo;
}

/** Resolves each reference to a definition of its name. First by scope: in
    the innermost scope that has one, the last that ends before the reference;
    failing one before it in any scope, the first after it in the innermost
    scope that has the name, for names used above where they're defined. Then
    by name alone, among the tags' definitions: the last before the reference,
    else the first after it. A reference with no definition in the file isn't
    a use; nor is a name that spans lines. */
export function resolve(text: string, locals: Captures, tags: Tags): Names {
  const whole: Scope = { start: 0, end: text.length, inherits: "inherits" };
  const scopes = [whole, ...distinct(locals.scopes)].sort(byStart);
  const definitions = distinct([...locals.definitions, ...tags.definitions]);
  const references = distinct([...locals.references, ...tags.references]);
  const name = (r: Range) => text.slice(r.start, r.end);
  const key = (r: Range) => r.start * (text.length + 1) + r.end;
  const scoped = new Set(locals.definitions.map(key));
  const tagged = new Set(tags.definitions.map(key));

  const named: Map<string, DefId[]>[] = scopes.map(() => new Map());
  const anywhere = new Map<string, DefId[]>();
  const add = (table: Map<string, DefId[]>, id: DefId) => {
    const n = name(definitions[id]!);
    table.set(n, [...(table.get(n) ?? []), id]);
  };
  const defAt = new Map<number, DefId>();
  enclosing(scopes, definitions).forEach((chain, id) => {
    const d = definitions[id]!;
    if (scoped.has(key(d))) add(named[chain[chain.length - 1]!]!, id);
    if (tagged.has(key(d))) add(anywhere, id);
    defAt.set(d.start, id);
  });

  const byName = (r: Range): DefId | undefined => {
    const ids = anywhere.get(name(r)) ?? [];
    return ids.filter((id) => definitions[id]!.end <= r.start).pop() ?? ids[0];
  };
  const byScope = (chain: number[], r: Range): DefId | undefined => {
    let later: DefId | undefined;
    for (let i = chain.length - 1; i >= 0; i--) {
      const ids = named[chain[i]!]!.get(name(r)) ?? [];
      const before = ids.filter((id) => definitions[id]!.end <= r.start).pop();
      if (before !== undefined) return before;
      later ??= ids[0];
      switch (scopes[chain[i]!]!.inherits) {
        case "inherits":
          continue;
        case "isolated":
          return later;
      }
    }
    return later;
  };

  const starts = lineStarts(text);
  const lines: Use[][] = starts.map(() => []);
  const defs: Def[] = definitions.map((d) => {
    const line = lineAt(starts, d.start);
    return { line, start: d.start - starts[line]!, end: d.end - starts[line]! };
  });
  const use = (r: Range, def: DefId) => {
    const line = lineAt(starts, r.start);
    if (lineAt(starts, Math.max(r.start, r.end - 1)) !== line) return;
    lines[line]!.push([r.start - starts[line]!, r.end - starts[line]!, def]);
  };
  definitions.forEach(use);
  enclosing(scopes, references).forEach((chain, i) => {
    const r = references[i]!;
    const own = defAt.get(r.start);
    if (own !== undefined && definitions[own]!.end === r.end) return;
    const def = byScope(chain, r) ?? byName(r);
    if (def !== undefined) use(r, def);
  });
  for (const l of lines) l.sort((a, b) => a[0] - b[0]);
  return { defs, lines };
}
