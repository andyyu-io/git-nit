import { test } from "node:test";
import assert from "node:assert/strict";
import { memo } from "./memo.ts";

test("asks once for each key, even before the answer is in", async () => {
  const asked: string[] = [];
  const read = memo(
    (dir: string, name: string) => `${dir}/${name}`,
    async (dir, name) => {
      asked.push(name);
      return `${name} in ${dir}`;
    },
  );
  const answers = await Promise.all([read("lib", "a"), read("lib", "a"), read("lib", "b")]);
  assert.deepEqual(answers, ["a in lib", "a in lib", "b in lib"]);
  assert.equal(await read("lib", "a"), "a in lib");
  assert.deepEqual(asked, ["a", "b"]);
});

test("forgets a failure, and asks again", async () => {
  let times = 0;
  const read = memo(
    (name: string) => name,
    async (name) => {
      times += 1;
      if (times === 1) throw new Error("no answer");
      return name;
    },
  );
  const [first, second] = [read("a"), read("a")];
  await assert.rejects(first, /no answer/);
  await assert.rejects(second, /no answer/);
  assert.equal(await read("a"), "a");
  assert.equal(times, 2);
});
