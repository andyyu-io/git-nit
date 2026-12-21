// Playwright's web server (playwright.config.ts): makes the fixture (fixture.ts) in a
// temporary directory and serves it with git nit serve, as the viewer at `now`, until stopped.
import { spawn } from "node:child_process";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { build, fakeTime, gitNit, now, origin, viewer } from "./fixture.ts";

const repo = mkdtempSync(join(tmpdir(), "git-nit-screenshots-"));
build(repo);
const server = spawn("faketime", ["-f", fakeTime(now.toISOString()), gitNit, "serve", "--port", new URL(origin).port], {
  cwd: repo,
  env: { ...process.env, TZ: "UTC", DONT_FAKE_MONOTONIC: "1", GIT_NIT_AUTHOR: viewer },
  stdio: "inherit",
});
const stop = () => server.kill();
process.on("SIGINT", stop);
process.on("SIGTERM", stop);
server.on("exit", (code) => {
  rmSync(repo, { recursive: true, force: true });
  process.exit(code ?? 0);
});
