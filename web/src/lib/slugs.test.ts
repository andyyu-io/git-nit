import { test } from "node:test";
import assert from "node:assert/strict";
import { createSlugs } from "./slugs.ts";

test("a heading is named as GitHub names it", () => {
  const slug = createSlugs();
  assert.equal(slug("With opam, without Nix"), "with-opam-without-nix");
  assert.equal(slug("What's `git nit`?"), "whats-git-nit");
  assert.equal(slug("a_b - c"), "a_b---c");
  assert.equal(slug("Über uns"), "über-uns");
});

test("headings with the same text are numbered", () => {
  const slug = createSlugs();
  assert.deepEqual(["Use", "Use", "Use 1", "Use"].map(slug), ["use", "use-1", "use-1-1", "use-2"]);
});
