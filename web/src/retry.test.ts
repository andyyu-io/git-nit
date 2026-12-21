import { test } from "node:test";
import assert from "node:assert/strict";
import { retry } from "./retry.ts";

/** An attempt that fails the first `failures` times it's called. */
function failing(failures: number) {
  const calls = { n: 0 };
  const attempt = async () => {
    calls.n++;
    if (calls.n <= failures) throw new Error(`failure ${calls.n}`);
    return calls.n;
  };
  return { calls, attempt };
}

test("an attempt that succeeds is made once", async () => {
  const { calls, attempt } = failing(0);
  assert.equal(await retry(attempt, [0, 0]), 1);
  assert.equal(calls.n, 1);
});

test("a failed attempt is tried again", async () => {
  const { calls, attempt } = failing(2);
  assert.equal(await retry(attempt, [0, 0]), 3);
  assert.equal(calls.n, 3);
});

test("it gives up after one more try than there are delays, with the last error", async () => {
  const { calls, attempt } = failing(5);
  await assert.rejects(retry(attempt, [0, 0]), /failure 3/);
  assert.equal(calls.n, 3);
});

test("it waits each delay before trying again", async () => {
  const { attempt } = failing(2);
  const start = Date.now();
  await retry(attempt, [20, 40]);
  assert.ok(Date.now() - start >= 55);
});
