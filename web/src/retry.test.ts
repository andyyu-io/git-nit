import { test } from "node:test";
import assert from "node:assert/strict";
import { createServer, type Server } from "node:http";
import type { AddressInfo } from "node:net";
import { ApiError, NoAnswer, send } from "./failure.ts";
import { retry } from "./retry.ts";

/** A server that answers each request with the next of `statuses`, then 200, and counts the requests. */
async function answering(...statuses: number[]) {
  const calls = { n: 0 };
  const server: Server = createServer((_, response) => {
    const status = statuses[calls.n++] ?? 200;
    response.writeHead(status, { "content-type": "application/json" });
    response.end(JSON.stringify(status === 200 ? calls.n : { error: "failed", message: `failure ${calls.n}` }));
  });
  await new Promise<void>((ok) => server.listen(0, "127.0.0.1", ok));
  const url = `http://127.0.0.1:${(server.address() as AddressInfo).port}/`;
  const attempt = async () => (await send(url)).json();
  return { calls, attempt, stop: () => server.close() };
}

/** A URL nothing listens on. */
async function nobody(): Promise<string> {
  const server = createServer();
  await new Promise<void>((ok) => server.listen(0, "127.0.0.1", ok));
  const { port } = server.address() as AddressInfo;
  await new Promise((ok) => server.close(ok));
  return `http://127.0.0.1:${port}/`;
}

test("an attempt that succeeds is made once", async () => {
  const { calls, attempt, stop } = await answering();
  assert.equal(await retry(attempt, [0, 0]), 1);
  assert.equal(calls.n, 1);
  stop();
});

test("a server error is tried again, and the answer after it returned", async () => {
  const { calls, attempt, stop } = await answering(500, 503);
  assert.equal(await retry(attempt, [0, 0]), 3);
  assert.equal(calls.n, 3);
  stop();
});

test("a client error fails at once", async () => {
  const { calls, attempt, stop } = await answering(404);
  await assert.rejects(retry(attempt, [0, 0]), (e) => e instanceof ApiError && e.fault === "client" && e.status === 404);
  assert.equal(calls.n, 1);
  stop();
});

test("a request with no answer is tried again, and fails as the last try did", async () => {
  const url = await nobody();
  const calls = { n: 0 };
  const attempt = () => {
    calls.n++;
    return send(url);
  };
  await assert.rejects(retry(attempt, [0, 0]), NoAnswer);
  assert.equal(calls.n, 3);
});

test("it gives up after one more try than there are delays, with the last error", async () => {
  const { calls, attempt, stop } = await answering(500, 500, 500, 500);
  await assert.rejects(retry(attempt, [0, 0]), /failure 3/);
  assert.equal(calls.n, 3);
  stop();
});

test("it waits each delay before trying again", async () => {
  const { attempt, stop } = await answering(500, 500);
  const start = Date.now();
  await retry(attempt, [20, 40]);
  assert.ok(Date.now() - start >= 55);
  stop();
});

test("a failure that isn't a request's fails at once", async () => {
  const calls = { n: 0 };
  const attempt = async () => {
    calls.n++;
    throw new Error("a bug");
  };
  await assert.rejects(retry(attempt, [0, 0]), /a bug/);
  assert.equal(calls.n, 1);
});
