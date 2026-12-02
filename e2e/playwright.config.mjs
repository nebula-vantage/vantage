import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { defineConfig, devices } from "@playwright/test";

// Each run starts the desktop web app from this checkout on an empty game library.
const root = resolve(import.meta.dirname, "..");
const port = Number(process.env.VANTAGE_E2E_PORT ?? 8799);
const library = mkdtempSync(join(tmpdir(), "vantage-e2e-"));

export default defineConfig({
  testDir: "tests",
  forbidOnly: Boolean(process.env.CI),
  retries: process.env.CI ? 1 : 0,
  workers: 1,
  reporter: process.env.CI ? [["github"], ["list"]] : "list",
  use: { baseURL: `http://127.0.0.1:${port}`, trace: "retain-on-failure" },
  webServer: {
    command: `uv run --locked vantage-app --runs-dir "${library}" --port ${port}`,
    cwd: root,
    url: `http://127.0.0.1:${port}/games`,
    reuseExistingServer: false,
    stdout: "ignore",
    stderr: "pipe",
    timeout: 120_000,
  },
  projects: [{ name: "desktop", use: { ...devices["Desktop Chrome"] } }],
});
