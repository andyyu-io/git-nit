import { test } from "node:test";
import assert from "node:assert/strict";
import { rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import * as A from "./api.ts";
import { cli, cliText, git, serve, tempRepo } from "./testing.ts";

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

test("the server's JSON reads with the generated readers, and theirs with the server's", async () => {
  const dir = repo();
  const server = await serve(dir, "reviewer");
  try {
    const review = A.readReview(cli(dir, "you", "request", "Two"));
    const entry = A.readDraftEntry(cli(dir, "reviewer", "comment", String(review.id), "a.txt", "2", "-m", "why?"));
    assert.equal(entry.action.kind, "Start_thread");
    A.readDraft(cli(dir, "reviewer", "draft", String(review.id)));
    A.readSubmitted(cli(dir, "reviewer", "submit", String(review.id)));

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
    const requests: A.EntryRequest[] = [
      { kind: "Start_thread", value: { path: "a.txt", side: { kind: "Old" }, line_start: 2, line_end: 2, body: "and this?" } },
      { kind: "Reply", value: { thread: 1, body: "also" } },
      { kind: "Set_state", value: { thread: 1, state: { kind: "Resolved" } } },
    ];
    for (const request of requests) {
      const written = A.readDraftEntry(await post(drafts, A.writeEntryRequest(request)));
      assert.equal(written.action.kind, request.kind);
      const edited = await fetch(new URL(`${drafts}/${written.id}`, server.url), {
        method: "PATCH",
        headers: { "content-type": "application/json" },
        body: JSON.stringify(A.writeDraftEntryPatch({ body: "edited" })),
      });
      assert.equal(edited.status, 200, await edited.clone().text());
      assert.equal(A.readDraftEntry(await edited.json()).action.value.body, "edited");
    }
    A.readSubmitted(await post(`/api/reviews/${review.id}/batches`, A.writeBatchRequest({ verdict: { kind: "Comment" } })));

    const published = A.readBatch(
      await post(
        `/api/reviews/${review.id}/entries`,
        A.writeEntryRequest({ kind: "Reply", value: { thread: 1, body: "at once" } }),
      ),
    );
    assert.deepEqual(published.threads, [1]);

    const events = cliText(dir, "you", "watch", "--once", String(review.id));
    const kinds = events
      .trim()
      .split("\n")
      .map((l) => A.readEvent(JSON.parse(l)).kind);
    assert.ok(kinds.includes("Batch"), kinds.join());
    A.readEventPage(await (await fetch(new URL("/api/events?after=0", server.url))).json());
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
      body: JSON.stringify(A.writeReviewPatch({ state: { kind: "Closed" } })),
    });
    assert.equal(patched.status, 200, await patched.clone().text());
    const closed = A.readReview(await patched.json());
    assert.equal(closed.state.kind === "Closed" && closed.state.value.by.name, "reviewer");
    const listed = (
      (await (await fetch(new URL(`/api/reviews?state=${A.writeReviewStateKind({ kind: "Closed" })}`, server.url))).json()) as unknown[]
    ).map(A.readReviewSummary);
    assert.deepEqual(
      listed.map((r) => [r.id, r.state]),
      [[requested.id, closed.state]],
    );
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
