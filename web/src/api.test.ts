import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync, spawn } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { createInterface } from "node:readline";
import * as A from "./api.ts";

/* The server's JSON, read with the generated readers, and the generated
   writers' JSON, read by the server: run against the real binary. */

const binary = process.env.GIT_NIT;
if (!binary) throw new Error("set GIT_NIT to the git-nit binary (dune test does)");
const gitNit = resolve(binary);

function repo(): string {
  const dir = mkdtempSync(join(tmpdir(), "git-nit-api-"));
  const git = (...args: string[]) => execFileSync("git", args, { cwd: dir, stdio: "pipe" });
  git("init", "-q", "-b", "main");
  git("config", "user.name", "you");
  git("config", "user.email", "you@example.com");
  writeFileSync(join(dir, "a.txt"), "1\n2\n3\n");
  git("add", ".");
  git("commit", "-qm", "a");
  git("switch", "-qc", "topic");
  writeFileSync(join(dir, "a.txt"), "1\ntwo\n3\n");
  git("commit", "-qam", "two");
  return dir;
}

function cli(dir: string, as: string, ...args: string[]): unknown {
  const out = execFileSync(gitNit, [...args, "--as", as], { cwd: dir, encoding: "utf8" });
  return JSON.parse(out);
}

/** Starts `git nit serve` and gives its URL, and a way to stop it. */
async function serve(dir: string, as: string): Promise<{ url: string; stop: () => void }> {
  const child = spawn(gitNit, ["serve", "--as", as], { cwd: dir, stdio: ["ignore", "pipe", "inherit"] });
  const lines = createInterface({ input: child.stdout! });
  const first = await new Promise<string>((ok) => lines.once("line", ok));
  return { url: (JSON.parse(first) as { url: string }).url, stop: () => child.kill() };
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
    const requests: A.DraftRequest[] = [
      { kind: "Start_thread", value: { path: "a.txt", side: { kind: "Old" }, line_start: 2, line_end: 2, body: "and this?" } },
      { kind: "Reply", value: { thread: 1, body: "also" } },
      { kind: "Set_state", value: { thread: 1, state: { kind: "Resolved" } } },
    ];
    for (const request of requests) {
      const written = A.readDraftEntry(await post(drafts, A.writeDraftRequest(request)));
      assert.equal(written.action.kind, request.kind);
    }
    A.readSubmitted(await post(`/api/reviews/${review.id}/batches`, A.writeBatchRequest({ verdict: { kind: "Comment" } })));

    const events = execFileSync(gitNit, ["watch", "--once", String(review.id), "--as", "you"], {
      cwd: dir,
      encoding: "utf8",
    });
    const kinds = events
      .trim()
      .split("\n")
      .map((l) => A.readEvent(JSON.parse(l)).kind);
    assert.ok(kinds.includes("Batch"), kinds.join());
    A.readEventPage(await (await fetch(new URL("/api/events?after=0", server.url))).json());
    A.readReviewDetail(await (await fetch(new URL(`/api/reviews/${review.id}`, server.url))).json());
    const blob = execFileSync("git", ["rev-parse", "HEAD:a.txt"], { cwd: dir, encoding: "utf8" }).trim();
    const viewed = await fetch(new URL(`/api/reviews/${review.id}/viewed/a.txt`, server.url), {
      method: "PUT",
      headers: { "content-type": "application/json" },
      body: JSON.stringify(A.writeViewedRequest({ new_blob: blob })),
    });
    assert.deepEqual(A.readViewedFiles(await viewed.json()).files, [{ path: "a.txt", old_blob: undefined, new_blob: blob }]);

    execFileSync("git", ["branch", "other", "main"], { cwd: dir });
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
