import { expect, test, type Page } from "@playwright/test";
import { join } from "node:path";
import { now } from "./fixture.ts";

/** The nix-built grammars (nix build .#grammars), served in place of the published ones. */
const grammars = process.env.GIT_NIT_GRAMMARS;
const published = "https://git-nit.andyyu.io/grammars/";

/** Opens a page at the fixture's time, with the grammars served from the nix build, and
    checks no request it made failed. */
async function open(page: Page, path: string): Promise<void> {
  if (!grammars) throw new Error("GIT_NIT_GRAMMARS isn't set: run the tests with npm run screenshots");
  const failed: string[] = [];
  page.on("requestfailed", (r) => failed.push(`${r.url()}: ${r.failure()?.errorText}`));
  page.on("response", (r) => {
    if (r.status() >= 400) failed.push(`${r.url()}: ${r.status()}`);
  });
  await page.context().route(`${published}**`, (route) =>
    route.fulfill({ path: join(grammars, route.request().url().slice(published.length)) }),
  );
  await page.clock.setFixedTime(now);
  await page.goto(path);
  await page.waitForLoadState("networkidle");
  expect(failed).toEqual([]);
}

test("review list", async ({ page }) => {
  await open(page, "/");
  await expect(page.getByRole("link", { name: "Retry failed jobs with backoff" })).toBeVisible();
  await expect(page).toHaveScreenshot("review-list.png", { fullPage: true });
});

test("conversation", async ({ page }) => {
  await open(page, "/reviews/3");
  await expect(page.getByText("Checked in parseOptions now.")).toBeVisible();
  await expect(page).toHaveScreenshot("conversation.png", { fullPage: true });
});

test("commits", async ({ page }) => {
  await open(page, "/reviews/3/commits");
  await expect(page.getByText("Retry a failed job with backoff")).toBeVisible();
  await expect(page).toHaveScreenshot("commits.png", { fullPage: true });
});

test("files, highlighted", async ({ page }) => {
  await open(page, "/reviews/3/files");
  await expect(page.locator(".diff .hl-keyword").first()).toBeVisible();
  await expect(page).toHaveScreenshot("files.png");
});
