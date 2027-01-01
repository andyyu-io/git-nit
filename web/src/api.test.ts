import { test } from "node:test";
import assert from "node:assert/strict";
import { rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import * as A from "./api.ts";
import { cli, cliText, git, serve, tempRepo } from "./lib/testing.ts";

/* The server's JSON, read with the generated readers, and the generated
   writers' JSON, read by the server: run against the real binary. */

function repo(): string {
  const dir = tempRepo();
  writeFileSync(join(dir, "a.txt"), "1\n2\n3\n");
  git(dir, "add", ".");
  git(dir, "commit", "-qm", "a");
  git(dir, "switch", "-qc", "topic");
  writeFileSync(join(dir, "a.txt"), "1\ntwo\n3\n");
  git(dir, "commit", "-qam", "two");
  return dir;
}

/** What JSON holds of a value: fields that are undefined are left out. */
const asJson = (value: unknown) => JSON.parse(JSON.stringify(value));

test("the server's JSON reads with the generated readers, and theirs with the server's", async () => {
  const dir = repo();
  const server = await serve(dir, "reviewer");
  try {
    const review = A.readReview(cli(dir, "you", "review", "request", "Two"));
    const entry = A.readDraftEntry(cli(dir, "reviewer", "thread", "start", String(review.id), "a.txt", "2", "-m", "why?"));
    assert.equal(entry.action.kind, "Start_thread");
    A.readDraft(cli(dir, "reviewer", "draft", "show", String(review.id)));
    A.readSubmitted(cli(dir, "reviewer", "draft", "submit", String(review.id)));

    const post = async (path: string, body: unknown) => {
      const r = await fetch(new URL(path, server.url), {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify(body),
      });
      assert.equal(r.status, 200, await r.clone().text());
      return r.json();
    };
    const drafts = `/api/reviews/${review.id}/draft/entries`;
    const requests: A.DraftRequest[] = [
      { kind: "Start_thread", value: { path: "a.txt", side: { kind: "Old" }, line_start: 2, line_end: 2, body: "and this?" } },
      { kind: "Reply", value: { thread: 1, body: "also" } },
      { kind: "Set_state", value: { thread: 1, state: { kind: "Resolved" } } },
    ];
    const requestKinds = { Start_thread: "start_thread", Reply: "reply", Set_state: "set_state" };
    for (const request of requests) {
      const sent = asJson(A.writeDraftRequest(request));
      assert.equal(sent.kind, requestKinds[request.kind]);
      assert.deepEqual(asJson(A.readDraftRequest(sent)), asJson(request));
      const answer = await post(drafts, sent);
      assert.equal(answer.action.kind, requestKinds[request.kind]);
      const written = A.readDraftEntry(answer);
      assert.equal(written.action.kind, request.kind);
      assert.deepEqual(asJson(A.writeDraftEntry(written)), answer);
      const edited = await fetch(new URL(`${drafts}/${written.id}`, server.url), {
        method: "PATCH",
        headers: { "content-type": "application/json" },
        body: JSON.stringify(A.writeDraftEntryPatch({ body: "edited" })),
      });
      assert.equal(edited.status, 200, await edited.clone().text());
      assert.equal(A.readDraftEntry(await edited.json()).action.value.body, "edited");
    }
    A.readSubmitted(await post(`/api/reviews/${review.id}/batches`, A.writeBatchRequest({ verdict: { kind: "Comment" } })));

    const comment = A.readReviewComment(await post(`/api/reviews/${review.id}/comments`, A.writeReviewCommentRequest({ body: "Nice" })));
    assert.equal(comment.body, "Nice");

    const events = cliText(dir, "you", "review", "watch", "--once", String(review.id));
    const watched = events
      .trim()
      .split("\n")
      .map((l) => JSON.parse(l));
    assert.ok(watched.some((e) => e.kind === "comment"), events);
    for (const event of watched) assert.deepEqual(asJson(A.writeWatchEvent(A.readWatchEvent(event))), event);
    const page = await (await fetch(new URL("/api/events?after=0", server.url))).json();
    assert.deepEqual([...new Set(page.events.map((e: { event: { kind: string } }) => e.event.kind))], ["snapshot", "batch", "review_comment"]);
    assert.deepEqual(asJson(A.writeEventPage(A.readEventPage(page))), page);
    const detail = A.readReviewDetail(await (await fetch(new URL(`/api/reviews/${review.id}`, server.url))).json());
    assert.deepEqual(detail.state, { kind: "Open" });
    const blob = git(dir, "rev-parse", "HEAD:a.txt").trim();
    const older = git(dir, "rev-parse", "main:a.txt").trim();
    const tick = (blobs: A.FileBlobs) =>
      fetch(new URL(`/api/reviews/${review.id}/viewed/a.txt`, server.url), {
        method: "PUT",
        headers: { "content-type": "application/json" },
        body: JSON.stringify(A.writeFileBlobs(blobs)),
      });
    const ticks: A.FileBlobs[] = [
      { kind: "Added", value: blob },
      { kind: "Deleted", value: older },
      { kind: "Changed", value: { old_blob: older, new_blob: blob } },
    ];
    for (const blobs of ticks) {
      const viewed = await tick(blobs);
      assert.deepEqual(A.readViewedFiles(await viewed.json()).files, [{ path: "a.txt", blobs }]);
    }

    git(dir, "branch", "other", "main");
    const requested = A.readReview(
      await post(
        "/api/reviews",
        A.writeReviewRequest({
          title: "Other",
          body: "",
          branch: "other",
          author: { name: "bot", kind: { kind: "Agent" } },
        }),
      ),
    );
    assert.deepEqual(requested.author, { name: "bot", kind: { kind: "Agent" } });
    const patched = await fetch(new URL(`/api/reviews/${requested.id}`, server.url), {
      method: "PATCH",
      headers: { "content-type": "application/json" },
      body: JSON.stringify(A.writeReviewPatch({ state: { kind: "Cancelled" } })),
    });
    assert.equal(patched.status, 200, await patched.clone().text());
    const closed = A.readReview(await patched.json());
    assert.equal(closed.state.kind === "Closed" && closed.state.value.by.name, "reviewer");
    const pageOf = async (query: string) =>
      A.readReviewPage(await (await fetch(new URL(`/api/reviews?${query}`, server.url))).json());
    const listed = await pageOf(`state=${A.writeReviewStateKind({ kind: "Cancelled" })}`);
    assert.deepEqual(
      listed.reviews.map((r) => [r.id, r.state]),
      [[requested.id, closed.state]],
    );
    const counts = A.readReviewCounts(await (await fetch(new URL("/api/reviews/counts", server.url))).json());
    assert.deepEqual(counts, { open_: 1, merged: 0, cancelled: 1 });
    const first = await pageOf("limit=1");
    assert.deepEqual(first.reviews.map((r) => r.id), [requested.id]);
    const second = await pageOf(`limit=1&after=${encodeURIComponent(first.next!)}`);
    assert.deepEqual([second.reviews.map((r) => r.id), second.next], [[review.id], undefined]);
    const branches = A.readBranchPage(await (await fetch(new URL("/api/branches?limit=1", server.url))).json());
    assert.equal(branches.branches.length, 1);
    assert.ok(branches.next);
    const authors = ((await (await fetch(new URL("/api/authors", server.url))).json()) as unknown[]).map(A.readAuthor);
    assert.deepEqual(
      authors.map((a) => `${a.name} ${a.kind.kind}`),
      ["bot Agent", "reviewer Person", "you Person"],
    );
  } finally {
    server.stop();
    rmSync(dir, { recursive: true, force: true });
  }
});
