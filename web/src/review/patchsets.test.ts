import { test } from "node:test";
import assert from "node:assert/strict";
import { rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import * as A from "../api.ts";
import {
  betweenRange,
  choices,
  compared,
  fromBase,
  label,
  lastReviewed,
  movedBase,
  ownRange,
  pushed,
  patchsetChange,
  pushedRange,
  quotedCommit,
  touched,
} from "./patchsets.ts";
import { cli, git, serve, tempRepo } from "../lib/testing.ts";

const agent: A.Author = { name: "agent", kind: { kind: "Agent" } };
const you: A.Author = { name: "you", kind: { kind: "Person" } };
const carol: A.Author = { name: "carol", kind: { kind: "Person" } };

const patchset = (n: number, base = "b", base_branch = "main", head = `h${n}`): A.Patchset => ({
  n,
  base_branch,
  base,
  head,
  seen_at: "2026-01-01T00:00:00.000000Z",
});

const batch = (n: number, author: A.Author, patchset: number): A.Batch => ({
  n,
  author,
  verdict: { kind: "Comment" },
  comment: { n, author, body: "Nice", batch: n, created_at: "2026-01-01T00:00:00.000000Z" },
  patchset,
  threads: [],
  submitted_at: "2026-01-02T00:00:00.000000Z",
});

const review = (patchsets: A.Patchset[], batches: A.Batch[] = []): A.ReviewDetail => ({
  id: 1,
  title: "Change a",
  author: agent,
  branch: "feature",
  base: "main",
  state: { kind: "Open" },
  latest_patchset: patchsets.length,
  open_threads: 0,
  addressed_threads: 0,
  created_at: "2026-01-01T00:00:00.000000Z",
  updated_at: "2026-01-01T00:00:00.000000Z",
  body: "",
  patchsets,
  batches,
  comments: [],
  threads: [],
  verdicts: [],
  valid_transitions: [],
});

const three = [patchset(1), patchset(2), patchset(3, "b2")];

test("a quote is from its patchset's base on the old side and its head on the new", () => {
  const r = review(three);
  assert.equal(quotedCommit(r, 1, { kind: "Old" }), "b");
  assert.equal(quotedCommit(r, 1, { kind: "New" }), "h1");
  assert.equal(quotedCommit(r, 3, { kind: "Old" }), "b2");
  assert.equal(quotedCommit(r, 4, { kind: "New" }), undefined);
});

test("a patchset's own range is base to head, and between two is head to head", () => {
  assert.deepEqual(ownRange(three[2]!), { from: "b2", to: "h3" });
  assert.deepEqual(betweenRange(three[0]!, three[2]!), { from: "h1", to: "h3" });
});

test("a pushed patchset shows what its push changed, and the first its own changes", () => {
  const r = review(three);
  assert.deepEqual(pushedRange(r, three[0]!), { from: "b", to: "h1" });
  assert.deepEqual(pushedRange(r, three[2]!), { from: "h2", to: "h3" });
});

test("a patchset says whether it was pushed, given a new base branch, or both", () => {
  const ps = [patchset(1, "b", "feature"), patchset(2, "b", "feature"), patchset(3, "m", "main", "h2"), patchset(4, "n", "other")];
  const r = review(ps);
  assert.deepEqual(patchsetChange(r, ps[0]!), { kind: "started" });
  assert.deepEqual(patchsetChange(r, ps[1]!), { kind: "pushed", base: undefined });
  assert.deepEqual(patchsetChange(r, ps[2]!), { kind: "rebased", base: { from: "feature", to: "main" } });
  assert.deepEqual(patchsetChange(r, ps[3]!), { kind: "pushed", base: { from: "main", to: "other" } });
});

test("a range is named by the patchsets it compares", () => {
  const r = review(three);
  const name = (from: string, to: string) => {
    const c = compared(r, { from, to });
    return c && label(r, c);
  };
  assert.equal(name("b2", "h3"), "patchset 3");
  assert.equal(name("h1", "h3"), "changes since patchset 1");
  assert.equal(name("h1", "h2"), "patchset 1..2");
});

test("a range that isn't a patchset's or from an older head to a newer is not compared", () => {
  const r = review(three);
  assert.equal(compared(r, { from: "h3", to: "h1" }), undefined);
  assert.equal(compared(r, { from: "h2", to: "h2" }), undefined);
  assert.equal(compared(r, { from: "x", to: "h3" }), undefined);
  assert.equal(compared(r, { from: "b", to: "h3" }), undefined);
});

test("a head the branch came back to is its newest patchset", () => {
  const back = { ...patchset(3), head: "h1" };
  const r = review([patchset(1), patchset(2), back, patchset(4)]);
  assert.deepEqual(compared(r, { from: "h1", to: "h4" }), { kind: "between", from: back, to: r.patchsets[3] });
});

test("since your last review is the patchset your last batch was on", () => {
  const r = review(three, [batch(1, you, 1), batch(2, carol, 2), batch(3, you, 2), batch(4, agent, 3)]);
  assert.equal(lastReviewed(r, you)?.n, 2);
  assert.equal(lastReviewed(r, carol)?.n, 2);
});

test("since your last review isn't offered without a batch of yours or when it was on the latest patchset", () => {
  assert.equal(lastReviewed(review(three, [batch(1, carol, 1)]), you), undefined);
  assert.equal(lastReviewed(review(three, [batch(1, you, 1), batch(2, you, 3)]), you), undefined);
});

test("replying after your last review doesn't move it", () => {
  const reply = { ...batch(2, you, 3), comment: undefined };
  assert.equal(lastReviewed(review(three, [batch(1, you, 1), reply]), you)?.n, 1);
});

test("a review comment after your last review doesn't move it", () => {
  const comment: A.ReviewComment = { n: 1, author: you, body: "Nice", created_at: "2026-01-09T00:00:00.000000Z" };
  assert.equal(lastReviewed({ ...review(three, [batch(1, you, 1)]), comments: [comment] }, you)?.n, 1);
});

test("the picker offers the latest, since your last review, and since each older patchset", () => {
  const r = review(three, [batch(1, you, 1)]);
  assert.deepEqual(choices(r, you), [
    { label: "Latest patchset (3)" },
    { label: "Since your last review (patchset 1)", range: { from: "h1", to: "h3" } },
    { label: "Changes since patchset 2", range: { from: "h2", to: "h3" } },
    { label: "Changes since patchset 1", range: { from: "h1", to: "h3" } },
  ]);
  assert.deepEqual(choices(review([patchset(1)]), you), [{ label: "Latest patchset (1)" }]);
});

test("the base moved only between two patchsets whose bases differ", () => {
  const r = review(three);
  const between = (from: string, to: string) => movedBase(compared(r, { from, to }));
  assert.deepEqual(between("h1", "h3"), { kind: "between", from: three[0], to: three[2] });
  assert.equal(between("h1", "h2"), undefined);
  assert.equal(between("b2", "h3"), undefined);
  assert.equal(movedBase(undefined), undefined);
});

const version = (path: string): A.FileVersion => ({ path, blob: `blob-${path}`, mode: { kind: "Regular" } });

const file = (status: A.FileStatus["kind"], old?: string, new_?: string): A.FileDiff => ({
  status: { kind: status } as A.FileStatus,
  old: old === undefined ? undefined : version(old),
  new_: new_ === undefined ? undefined : version(new_),
  similarity: undefined,
  changes: { kind: "Text", value: "" },
  generated: false,
});

const diff = (...files: A.FileDiff[]): A.Diff => ({ from_: "x", to_: "y", files });

test("a file came from the base when neither patchset's own diff has it on either side", () => {
  const t = touched([diff(file("Renamed", "old.txt", "new.txt")), diff(file("Deleted", "gone.txt"))]);
  assert.deepEqual([...t].sort(), ["gone.txt", "new.txt", "old.txt"]);
  assert.equal(fromBase(file("Modified", "base.txt", "base.txt"), t), true);
  assert.equal(fromBase(file("Added", undefined, "added.txt"), t), true);
  assert.equal(fromBase(file("Modified", "new.txt", "new.txt"), t), false);
  assert.equal(fromBase(file("Renamed", "old.txt", "moved.txt"), t), false);
  assert.equal(fromBase(file("Added", undefined, "gone.txt"), t), false);
});

test("across a rebase, the files only the base changed are told apart from the branch's", async () => {
  const dir = tempRepo();
  const put = (path: string, text: string) => writeFileSync(join(dir, path), text);
  const commit = (message: string) => {
    git(dir, "add", "-A");
    git(dir, "commit", "-qm", message);
  };
  put("a.txt", "a\n");
  put("c.txt", "c\n");
  commit("base");
  git(dir, "switch", "-qc", "topic");
  put("a.txt", "a on topic\n");
  commit("a");
  const id = A.readReview(cli(dir, "agent", "review", "request", "Topic")).id;
  git(dir, "switch", "-q", "main");
  put("c.txt", "c on main\n");
  put("d.txt", "d\n");
  commit("main moves");
  git(dir, "switch", "-q", "topic");
  git(dir, "rebase", "-q", "main");
  put("b.txt", "b\n");
  put("c.txt", "c on main and topic\n");
  commit("b and c");
  const server = await serve(dir, "you");
  try {
    const r = A.readReviewDetail(cli(dir, "you", "review", "show", String(id)));
    const [first, second] = r.patchsets;
    assert.ok(first && second, "two patchsets");
    const read = async (from: A.Oid, to: A.Oid) =>
      A.readDiff(await (await fetch(new URL(`/api/diff?from=${from}&to=${to}`, server.url))).json());
    const moved = movedBase(compared(r, betweenRange(first, second)));
    assert.ok(moved, "the base moved");
    const own = touched(await Promise.all([read(first.base, first.head), read(second.base, second.head)]));
    const between = await read(first.head, second.head);
    const paths = (fs: A.FileDiff[]) => fs.map((f) => (f.new_ ?? f.old)!.path);
    assert.deepEqual(paths(between.files.filter((f) => fromBase(f, own))), ["d.txt"]);
    assert.deepEqual(paths(between.files.filter((f) => !fromBase(f, own))), ["b.txt", "c.txt"]);
  } finally {
    server.stop();
    rmSync(dir, { recursive: true, force: true });
  }
});

test("the notice of a push names the patchsets since the one shown before", () => {
  assert.equal(pushed(1, 2), "Patchset 2 was pushed");
  assert.equal(pushed(1, 4), "Patchsets 2 to 4 were pushed");
});
