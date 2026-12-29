import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { Language, Parser, Query } from "web-tree-sitter";
import { byLanguageName, type Grammar } from "../lib/filetype.ts";
import type { Highlights } from "./highlight.ts";
import { compile, highlightText, type Loaded } from "./highlighter.ts";
import lock from "../grammars.lock.json" with { type: "json" };

/* Highlights with the real grammars, from nix build .#grammars: the dev shell
   sets GIT_NIT_GRAMMARS to them. */

const dir = process.env.GIT_NIT_GRAMMARS;
if (!dir) throw new Error("set GIT_NIT_GRAMMARS to the grammars' build (the dev shell does)");
const grammars = dir;

const ready = Parser.init();

async function languageOf(g: Grammar): Promise<Language> {
  await ready;
  return Language.load(readFileSync(join(grammars, g.wasm)));
}

const read = (path: string): string => readFileSync(join(grammars, path), "utf8");

async function load(g: Grammar): Promise<Loaded> {
  const language = await languageOf(g);
  const query = (path: string) => compile(language, read(path)).query;
  return { language, highlights: query(g.highlights), injections: g.injections && query(g.injections), patternPrecedence: g.patternPrecedence };
}

const grammar = (name: string): Grammar => {
  const g = byLanguageName(name);
  if (!g) throw new Error(`no grammar for ${name}`);
  return g;
};

/** The capture names on each line, as name:text for each run. */
function draw(text: string, h: Highlights): string[][] {
  return text
    .split("\n")
    .map((line, i) => (h.lines[i] ?? []).map(([s, e, id]) => `${h.names[id]}:${line.slice(s, e)}`));
}

/* The patterns disabled in each grammar's queries, by language and query
   file, as "pattern <index> (line <n>): #<predicate>". A grammar update that
   disables another fails here, so the lost highlights are seen. */
const disabledPatterns: Record<string, string[]> = {
  "cmake highlights": ["pattern 0 (line 1): #lua-match?", "pattern 30 (line 218): #lua-match?"],
  "javascript injections": ["pattern 3 (line 27): #offset!"],
  "tsx injections": ["pattern 3 (line 27): #offset!"],
  "typescript injections": ["pattern 3 (line 27): #offset!"],
  "zig highlights": [
    "pattern 3 (line 15): #lua-match?",
    "pattern 6 (line 35): #lua-match?",
    "pattern 46 (line 290): #lua-match?",
  ],
};

test("every grammar's queries compile, with the patterns whose predicates aren't evaluated disabled", async () => {
  const found: Record<string, string[]> = {};
  for (const name of Object.keys(lock)) {
    const g = grammar(name);
    const language = await languageOf(g);
    const files: [kind: string, path: string | undefined][] = [
      ["highlights", g.highlights],
      ["injections", g.injections],
    ];
    for (const [kind, path] of files) {
      if (path === undefined) continue;
      const source = read(path);
      const { query, disabled } = compile(language, source);
      const line = (pattern: number) => Buffer.from(source).subarray(0, query.startIndexForPattern(pattern)).toString().split("\n").length;
      if (disabled.length > 0)
        found[`${name} ${kind}`] = disabled.map((d) => `pattern ${d.pattern} (line ${line(d.pattern)}): #${d.predicate}`);
    }
  }
  assert.deepEqual(found, disabledPatterns);
});

test("a pattern with a predicate web-tree-sitter doesn't evaluate never matches", async () => {
  const js = await load(grammar("javascript"));
  const { query, disabled } = compile(
    js.language,
    `((identifier) @function (#eq? @function "f"))
      ((identifier) @constant (#lua-match? @constant "^%u+$"))`,
  );
  assert.deepEqual(disabled, [{ pattern: 1, predicate: "lua-match?" }]);
  const text = "f(A);\n";
  const lines = draw(text, await highlightText(text, grammar("javascript"), async () => ({ ...js, highlights: query, injections: undefined })));
  assert.deepEqual(lines[0], ["function:f"]);
});

test("a markdown fence is highlighted in its language, and the text around it as markdown", async () => {
  const text = ["# Title", "", "Some **bold** text.", "", "```ocaml", "let x = 1", "```", ""].join("\n");
  const lines = draw(text, await highlightText(text, grammar("markdown"), load));
  assert.deepEqual(lines[0], ["punctuation.special:#", "text.title:Title"]);
  assert.ok(lines[2]!.includes("text.strong:bold"), String(lines[2]));
  assert.ok(lines[2]!.includes("punctuation.delimiter:**"), String(lines[2]));
  assert.ok(lines[4]!.includes("punctuation.delimiter:```"), String(lines[4]));
  assert.ok(lines[5]!.includes("keyword:let"), String(lines[5]));
  assert.ok(lines[5]!.some((r) => r.endsWith(":1") && r.startsWith("number")), String(lines[5]));
});

test("a markdown link's destination is one run, but not in code", async () => {
  const text = ["[a](b.md#c) [d](<e f.md> \"t\") `[g](h.md)`", "", "[ref]: ./i.md", "", "```", "[j](k.md)", "```", ""].join("\n");
  const lines = draw(text, await highlightText(text, grammar("markdown"), load));
  const uris = lines.flat().filter((r) => r.startsWith("text.uri:"));
  assert.deepEqual(uris, ["text.uri:b.md#c", "text.uri:<e f.md>", "text.uri:./i.md"]);
});

test("a fence in a language no grammar has stays plain", async () => {
  const text = ["```brainfuck", "+++[>+<-]", "```", ""].join("\n");
  const lines = draw(text, await highlightText(text, grammar("markdown"), load));
  assert.deepEqual(lines[1], ["none:+++[>+<-]"]);
});

test("a fence in a block quote is parsed without the quote's markers", async () => {
  const text = ["> ```ocaml", "> let x =", ">   (* a", ">      b *) 1", "> ```", ""].join("\n");
  const lines = draw(text, await highlightText(text, grammar("markdown"), load));
  assert.ok(lines[1]!.includes("keyword:let"), String(lines[1]));
  assert.equal(lines[3]![0], "punctuation.special:> ", String(lines[3]));
  assert.ok(lines[3]!.some((r) => r.startsWith("comment:") && r.includes("b *)")), String(lines[3]));
});

test("a combined injection parses its ranges as one document", async () => {
  const text = "const t = html`<!-- ${x} -->`;\n";
  const lines = draw(text, await highlightText(text, grammar("typescript"), load));
  assert.ok(lines[0]!.includes("comment: -->"), String(lines[0]));
});

test("html's script element is highlighted as javascript", async () => {
  const text = "<script>const a = 1;</script>\n";
  const lines = draw(text, await highlightText(text, grammar("html"), load));
  assert.ok(lines[0]!.includes("keyword:const"), String(lines[0]));
});

test("powershell is highlighted with its own queries", async () => {
  const text = [
    "# Greets someone",
    "function Say-Hello {",
    "  param([string]$Name)",
    '  Write-Host "Hello, $($Name.ToUpper())"',
    "}",
    "",
  ].join("\n");
  const lines = draw(text, await highlightText(text, grammar("powershell"), load));
  assert.deepEqual(lines.slice(0, 4), [
    ["comment:# Greets someone"],
    ["keyword:function", "function:Say-Hello"],
    ["keyword:param", "type:string", "variable:$Name"],
    ['function:Write-Host', 'string:"Hello, $(', "variable:$Name", "string:.", "function:ToUpper", 'string:())"'],
  ]);
});

test("terraform is highlighted with nvim-treesitter's queries, the last pattern winning", async () => {
  const text = [
    "# Logs bucket",
    'resource "aws_s3_bucket" "logs" {',
    '  bucket        = "logs-${var.env}"',
    "  count         = 2",
    "  force_destroy = true",
    "  tags          = merge(var.tags, {})",
    "}",
    "",
  ].join("\n");
  const lines = draw(text, await highlightText(text, grammar("terraform"), load));
  assert.deepEqual(lines.slice(0, 6), [
    ["comment:# Logs bucket"],
    ["keyword:resource", 'string:"aws_s3_bucket"', 'string:"logs"', "punctuation.bracket:{"],
    [
      "variable.member:bucket",
      'string:"logs-',
      "punctuation.special:${",
      "variable.builtin:var",
      "punctuation.delimiter:.",
      "variable.member:env",
      "punctuation.special:}",
      'string:"',
    ],
    ["variable.member:count", "number:2"],
    ["variable.member:force_destroy", "boolean:true"],
    [
      "variable.member:tags",
      "function:merge",
      "punctuation.bracket:(",
      "variable.builtin:var",
      "punctuation.delimiter:.",
      "variable.member:tags",
      "punctuation.delimiter:,",
      "punctuation.bracket:{})",
    ],
  ]);
});

test("hcl is highlighted with nvim-treesitter's queries", async () => {
  const text = ['job "web" {', "  # Jobs", "  count   = 3", '  image   = "nginx:${version}"', "  enabled = false", "}", ""].join("\n");
  const lines = draw(text, await highlightText(text, grammar("hcl"), load));
  assert.deepEqual(lines.slice(0, 5), [
    ["keyword:job", 'string:"web"', "punctuation.bracket:{"],
    ["comment:# Jobs"],
    ["variable.member:count", "number:3"],
    ["variable.member:image", 'string:"nginx:', "punctuation.special:${", "variable:version", "punctuation.special:}", 'string:"'],
    ["variable.member:enabled", "boolean:false"],
  ]);
});

test("haskell is highlighted with nvim-treesitter's queries", async () => {
  const text = ["f :: Int -> a -> Int", "f x y = g x", ""].join("\n");
  const lines = draw(text, await highlightText(text, grammar("haskell"), load));
  assert.ok(lines[0]![0]!.startsWith("function:f"), String(lines[0]));
  for (const run of ["type:Int", "variable:a"]) assert.ok(lines[0]!.includes(run), `${run} in ${String(lines[0])}`);
  assert.deepEqual(lines[1], ["function:f", "variable.parameter:x", "variable.parameter:y", "operator:=", "function.call:g", "variable:x"]);
});

test("a capture whose name starts with an underscore is never drawn, and its predicates still hold", async () => {
  const js = await load(grammar("javascript"));
  const highlights = new Query(
    js.language,
    `((identifier) @function (#eq? @function "f"))
      ((identifier) @_name @variable (#eq? @_name "g"))
      (identifier) @_any`,
  );
  const text = "f(g, h);\n";
  const lines = draw(text, await highlightText(text, grammar("javascript"), async () => ({ ...js, highlights, injections: undefined, patternPrecedence: "last" })));
  assert.deepEqual(lines[0], ["function:f", "variable:g"]);
});

/* A characteristic line of each language, and runs it must have. Each language's
   line has a declaration or a call whose name gets its own capture, not variable,
   only under the language's pattern precedence. */
const characteristic: [language: string, text: string, runs: string[]][] = [
  ["c", "int main(void) { return foo(MAX_X, NULL); }", ["function:main", "function:foo", "constant:MAX_X"]],
  ["c-sharp", 'class A { void M() { Foo("hi"); } }', ["keyword:class", "type:A", "function:M", "function:Foo"]],
  ["clam", "int main(Lexer* lexer) { stdio::puts(MAX_X); }", ["type.builtin:int", "function:main", "type:Lexer", "variable.parameter:lexer", "module:stdio", "function.call:puts", "constant:MAX_X"]],
  ["clojure", '(defn greet [n] (str "hi " n))', ['string:"hi "']],
  ["cmake", "set(FOO 1) add_executable(app main.c)", ["function.builtin:set", "variable:FOO", "function.builtin:add_executable"]],
  ["cpp", "template <typename T> int main() { return MAX_X; }", ["keyword:typename", "function:main", "constant:MAX_X"]],
  ["css", "a:hover { --x: 1; }", ["attribute:hover", "property:--x"]],
  ["dart", 'void main() { print("hi"); }', ["keyword:void", "function:main", "function:print"]],
  ["dtd", "<!ELEMENT note (to)>", ["keyword:ELEMENT"]],
  ["elixir", "defmodule M do def f(x), do: IO.puts(x) end", ["keyword:defmodule", "keyword:def", "function:f", "function:puts"]],
  ["elm", 'port send : String -> Cmd msg', ["keyword.other.port.elm:port", "function.elm:send"]],
  ["erlang", 'f(X) -> case X of _ -> g("hi") end.', ["keyword:case", "function:f", "function:g"]],
  ["fish", 'function greet; echo "hi"; end', ["keyword:function"]],
  ["gleam", 'pub fn main() { io.println("hi") }', ["keyword:fn", "function:main", "module:io", "function:println"]],
  ["go", "func main() { fmt.Println(len(s)) }", ["function:main", "function.method:Println", "function:len"]],
  ["graphql", 'query Q { user(id: "1") { name } }', ["keyword:query"]],
  ["java", "class A { static final int MAX_X = 1; void m() { foo(); } }", ["type:A", "constant:MAX_X", "function.method:m", "function.method:foo"]],
  ["javascript", "function f(x) { return g(x); }", ["function:f", "variable.parameter:x", "function:g"]],
  ["json", "{\"a\": 1}", ["string.special.key:\"a\""]],
  ["kotlin", "fun m(x: Int): String = foo(x)", ["function:m", "function:foo"]],
  ["lua", "local function f(x) return print(x) end", ["function:f", "function.builtin:print"]],
  ["make", ".PHONY: all", ["function.builtin:.PHONY"]],
  ["nix", "{ pkgs }: builtins.map toString pkgs", ["variable.builtin:builtins", "function.builtin:map", "variable.parameter:pkgs"]],
  ["ocaml", "let rec f x = List.map g x", ["function:f", "function:map"]],
  ["ocaml-interface", "val f : int -> t", ["function:f", "type.builtin:int"]],
  ["php", "<?php class K { function __construct() { return strlen(self::MAX_X); } }", ["function.method:__construct"]],
  ["proto", "import \"google/protobuf/any.proto\";", ["string.special.path:\"google/protobuf/any.proto\""]],
  ["python", "def f(x): return print(len(x), MAX_X)", ["function:f", "function.builtin:print", "function.builtin:len", "constant:MAX_X"]],
  ["r", 'f <- function(x) print("hi")', ["keyword.function:function", "function:f", "function:print"]],
  ["ruby", "def m(x) = puts(MAX_X)", ["function.method:m", "function.method:puts", "constant:MAX_X"]],
  ["rust", "fn main() { let v = Vec::new(); }", ["type:Vec"]],
  ["scala", "object A { def m(x: Int): String = foo(x) }", ["method:m"]],
  ["sql", "SELECT COUNT(*) FROM t WHERE c = TRUE;", ["function.call:COUNT", "boolean:TRUE"]],
  ["svelte", "{#if a}<p>hi</p>{/if}", ["keyword:if"]],
  ["swift", 'func f() -> String { return g("hi") }', ["keyword.function:func", "function.method:f", "function.call:g"]],
  ["tsx", "const F = () => <div className=\"x\">{foo(MAX_X)}</div>;", ["tag:div", "function:foo", "constant:MAX_X"]],
  ["typescript", "function f<T>(x: T) { return g(MAX_X); }", ["function:f", "function:g", "constant:MAX_X"]],
  ["xml", "<a b=\"c\">&amp; &foo;</a>", ["tag:a", "constant.builtin:&amp;", "constant:&foo;"]],
  ["yaml", "key: value", ["property:key"]],
  ["zig", "const std = @import(\"std\");", ["module:std", "keyword.import:@import"]],
];

for (const [language, text, runs] of characteristic) {
  test(`${language} is highlighted with its own queries`, async () => {
    const lines = draw(text, await highlightText(text, grammar(language), load));
    for (const run of runs) assert.ok(lines[0]!.includes(run), `${run} in ${String(lines[0])}`);
  });
}

test("a javascript regex literal is highlighted as a regex", async () => {
  const text = "const r = /a+[0-9]/g;\n";
  const lines = draw(text, await highlightText(text, grammar("javascript"), load));
  assert.ok(lines[0]!.includes("constant.character:0"), String(lines[0]));
  assert.ok(lines[0]!.includes("operator:+"), String(lines[0]));
});

test("a javascript doc comment's tags are highlighted as jsdoc", async () => {
  const text = "/** @param {string} a */\n";
  const lines = draw(text, await highlightText(text, grammar("javascript"), load));
  assert.ok(lines[0]!.includes("keyword:@param"), String(lines[0]));
  assert.ok(lines[0]!.includes("type:string"), String(lines[0]));
});
