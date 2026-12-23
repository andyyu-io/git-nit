import { test } from "node:test";
import assert from "node:assert/strict";
import type * as A from "../api.ts";
import { added } from "./index-log.ts";

const answer = (started_at: string, text: string, next: number, ended = false): A.IndexLog => ({
  started_at,
  text,
  next,
  ended,
});

test("each answer is added to what was read of the run", () => {
  const first = added(undefined, answer("t1", "é\n", 3));
  assert.deepEqual(first, { startedAt: "t1", text: "é\n", next: 3, ended: false });
  assert.deepEqual(added(first, answer("t1", "b", 4, true)), { startedAt: "t1", text: "é\nb", next: 4, ended: true });
});

test("another run's output isn't added to the one before", () => {
  const first = added(undefined, answer("t1", "a\n", 2, true));
  assert.equal(added(first, answer("t2", "", 2)), undefined);
});
