import { execFileSync, spawn } from "node:child_process";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { createInterface } from "node:readline";

/* What the tests that run the real binary share. */

const binary = process.env.GIT_NIT;
if (!binary) throw new Error("set GIT_NIT to the git-nit binary (dune test does)");
const gitNit = resolve(binary);

/** A new git repository in a temporary directory, on main, with a committer set. */
export function tempRepo(): string {
  const dir = mkdtempSync(join(tmpdir(), "git-nit-web-"));
  git(dir, "init", "-q", "-b", "main");
  git(dir, "config", "user.name", "you");
  git(dir, "config", "user.email", "you@example.com");
  return dir;
}

export const git = (dir: string, ...args: string[]): string =>
  execFileSync("git", args, { cwd: dir, encoding: "utf8", stdio: "pipe" });

/** Runs a git-nit command as someone and reads its JSON. */
export function cli(dir: string, as: string, ...args: string[]): unknown {
  const out = execFileSync(gitNit, [...args, "--as", as], { cwd: dir, encoding: "utf8" });
  return JSON.parse(out);
}

/** The lines git-nit prints for a command run as someone. */
export const cliText = (dir: string, as: string, ...args: string[]): string =>
  execFileSync(gitNit, [...args, "--as", as], { cwd: dir, encoding: "utf8" });

/** Starts `git nit serve` and gives its URL, and a way to stop it. */
export async function serve(dir: string, as: string): Promise<{ url: string; stop: () => void }> {
  const child = spawn(gitNit, ["serve", "--no-open", "--as", as], { cwd: dir, stdio: ["ignore", "pipe", "inherit"] });
  const lines = createInterface({ input: child.stdout! });
  const first = await new Promise<string>((ok) => lines.once("line", ok));
  return { url: (JSON.parse(first) as { url: string }).url, stop: () => child.kill() };
}
