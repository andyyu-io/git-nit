// Screenshots of the web UI against a real git nit serve and a fixture repository
// (screenshots/fixture.ts), to see what a change does to how it looks. Fonts render
// differently on each OS, so the browser runs in Playwright's Linux image and the tests
// connect to it: npm run screenshots, or npm run screenshots -- --update-snapshots to accept a
// change (screenshots/run.sh).
import { defineConfig } from "@playwright/test";
import { origin } from "./screenshots/fixture.ts";

const wsEndpoint = process.env.GIT_NIT_PLAYWRIGHT_WS;
if (!wsEndpoint) throw new Error("GIT_NIT_PLAYWRIGHT_WS isn't set: run the tests with npm run screenshots");

const viewport = { width: 1280, height: 800 };

export default defineConfig({
  testDir: "screenshots",
  snapshotPathTemplate: "{testDir}/__screenshots__/{projectName}/{arg}{ext}",
  fullyParallel: true,
  forbidOnly: !!process.env.CI,
  reporter: process.env.CI ? [["list"], ["html", { open: "never" }]] : "list",
  expect: {
    toHaveScreenshot: { maxDiffPixels: 10 },
  },
  webServer: {
    command: "node screenshots/serve.ts",
    url: `${origin}/api/reviews`,
    reuseExistingServer: false,
    stdout: "pipe",
  },
  use: {
    baseURL: origin,
    locale: "en-US",
    timezoneId: "UTC",
    // The browser reaches git nit serve on this machine's loopback through the connection
    connectOptions: { wsEndpoint, exposeNetwork: "<loopback>" },
  },
  projects: [
    { name: "desktop", use: { viewport } },
    { name: "desktop-dark", use: { viewport, colorScheme: "dark" } },
  ],
});
