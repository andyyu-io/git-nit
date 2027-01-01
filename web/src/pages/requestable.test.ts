import { test } from "node:test";
import assert from "node:assert/strict";
import type * as A from "../api.ts";
import { requestable } from "./requestable.ts";

const branch: A.Branch = {
  name: "feature",
  head: {
    oid: "abc",
    parents: [],
    author: "Ann",
    authored_at: "2026-01-01T00:00:00Z",
    subject: "Add a feature",
    body: "",
  },
  compared: { base: "main", ahead: 2, behind: 1 },
};

test("a branch with commits of its own can be requested", () => {
  assert.equal(requestable(branch), true);
});

test("a branch with an open review can't be requested again", () => {
  assert.equal(requestable({ ...branch, review: 3 }), false);
});

test("a branch with nothing its base lacks isn't offered", () => {
  assert.equal(requestable({ ...branch, compared: { base: "main", ahead: 0, behind: 1 } }), false);
});

test("a branch whose base doesn't exist can be requested, on another", () => {
  assert.equal(requestable({ ...branch, compared: undefined }), true);
});
