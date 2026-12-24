import { test } from "node:test";
import assert from "node:assert/strict";
import { choice } from "./choice.ts";

const mode = (named: string | string[] | null | undefined) => choice("mode in a test", named, ["unified", "split"]);

test("an option is chosen by its name", () => {
  assert.equal(mode("split"), "split");
  assert.equal(mode("unified"), "unified");
});

test("the first option is chosen when none is named, and says nothing", (t) => {
  const warn = t.mock.method(console, "warn", () => {});
  assert.equal(mode(undefined), "unified");
  assert.equal(mode(null), "unified");
  assert.equal(warn.mock.callCount(), 0);
});

test("the first option is chosen for a name there isn't, with a warning", (t) => {
  const warn = t.mock.method(console, "warn", () => {});
  for (const named of ["", "sideways", ["split", "split"]]) assert.equal(mode(named), "unified");
  assert.equal(warn.mock.callCount(), 3);
});
