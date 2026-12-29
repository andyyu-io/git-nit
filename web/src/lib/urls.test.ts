import { test } from "node:test";
import assert from "node:assert/strict";
import { stretches } from "./urls.ts";

function check(text: string, urls: string[]) {
  const found = stretches(text);
  assert.equal(found.map((s) => s.text).join(""), text);
  assert.deepEqual(found.filter((s) => s.isUrl).map((s) => s.text), urls);
}

test("a URL is found in the text around it", () => {
  assert.deepEqual(stretches("see https://example.com/a?b=c#d for more"), [
    { text: "see ", isUrl: false },
    { text: "https://example.com/a?b=c#d", isUrl: true },
    { text: " for more", isUrl: false },
  ]);
  check("http://a.example and https://b.example", ["http://a.example", "https://b.example"]);
  check("http://localhost:8080/x http://127.0.0.1:80 http://[::1]:80/", [
    "http://localhost:8080/x",
    "http://127.0.0.1:80",
    "http://[::1]:80/",
  ]);
});

test("a text without a URL is one stretch", () => {
  assert.deepEqual(stretches("let x = 1"), [{ text: "let x = 1", isUrl: false }]);
  assert.deepEqual(stretches(""), []);
});

test("the punctuation after a URL isn't in it", () => {
  check("From https://example.com/a.b, or https://example.com.", ["https://example.com/a.b", "https://example.com"]);
  check("(https://example.com/a)", ["https://example.com/a"]);
  check('x = "https://example.com/a";', ["https://example.com/a"]);
  check("{!https://example.com/a}", ["https://example.com/a"]);
  check("**https://example.com/a**", ["https://example.com/a"]);
});

test("brackets opened in a URL are in it", () => {
  check("https://example.com/a_(b)", ["https://example.com/a_(b)"]);
  check("(https://example.com/a_(b))", ["https://example.com/a_(b)"]);
});

test("a markdown link's URL ends where the link does", () => {
  check("[SCIP](https://example.com/scip) files", ["https://example.com/scip"]);
  check("[a](https://a.example),[b](https://b.example)", ["https://a.example", "https://b.example"]);
  check("[https://a.example](https://b.example)", ["https://a.example", "https://b.example"]);
});

test("a template, another scheme or no host isn't a URL", () => {
  check('"https://github.com/${owner}/x"', []);
  check("https://example.com/users/{id}", []);
  check('"http://%s" "http://127.0.0.1:%a/"', []);
  check("https:// javascript:alert(1) ftp://example.com", []);
});
