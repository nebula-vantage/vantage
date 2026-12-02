// page.evaluate() and waitForFunction() callbacks run in the browser, where these exist.
/* global document, window */
import AxeBuilder from "@axe-core/playwright";
import { expect, test } from "@playwright/test";

const player = { name: "Alex Rivera", email: "alex@example.com", password: "correct horse battery" };

/** Collects page errors, console errors and warnings, and failed or 4xx/5xx requests. */
function watchForProblems(page) {
  const problems = [];
  page.on("pageerror", (error) => problems.push(`page error: ${error.message}`));
  page.on("console", (message) => {
    if (["error", "warning"].includes(message.type())) problems.push(`console ${message.type()}: ${message.text()}`);
  });
  page.on("requestfailed", (request) => {
    // Navigating away cancels in-flight media requests; that isn't a failure.
    if (!request.failure()?.errorText.includes("ERR_ABORTED")) problems.push(`request failed: ${request.url()}`);
  });
  page.on("response", (response) => {
    if (response.status() >= 400) problems.push(`HTTP ${response.status()}: ${response.url()}`);
  });
  return problems;
}

/** Creates the library's account on first use, then signs in with it. */
async function signIn(page) {
  await page.goto("/games");
  await expect(page.locator("#auth-page")).toBeVisible();
  if (await page.locator("#auth-name").isVisible()) await page.fill("#auth-name", player.name);
  await page.fill("#auth-email", player.email);
  await page.fill("#auth-password", player.password);
  await page.click("#auth-submit");
  await expect(page.locator("#games-page")).toBeVisible();
}

/** Waits for the network and any finite CSS transition or animation to finish. */
async function settle(page) {
  await page.waitForLoadState("networkidle");
  await page.waitForFunction(() =>
    document.getAnimations().every((animation) => animation.effect?.getTiming().iterations === Infinity || animation.playState !== "running"),
  );
}

async function seriousAccessibilityViolations(page) {
  await settle(page);
  const results = await new AxeBuilder({ page }).withTags(["wcag2a", "wcag2aa", "wcag21a", "wcag21aa"]).analyze();
  return results.violations
    .filter((violation) => ["serious", "critical"].includes(violation.impact))
    .map((violation) => `${violation.id} (${violation.impact}): ${violation.nodes.map((node) => node.target.join(" ")).join(", ")}`);
}

test("a new player creates an account and stays signed in", async ({ page }) => {
  const problems = watchForProblems(page);
  await signIn(page);
  await expect(page.getByRole("link", { name: new RegExp(player.name) })).toBeVisible();
  await page.reload();
  await expect(page.locator("#games-page")).toBeVisible();
  expect(problems).toEqual([]);
});

test("the sample game's overview, 3D replay and coaching work", async ({ page }) => {
  const problems = watchForProblems(page);
  await signIn(page);
  await page.getByRole("link", { name: /Explore the sample game/ }).click();
  await expect(page).toHaveURL(/\/games\/sample$/);
  await expect(page.getByRole("heading", { name: "Sample game", level: 1 })).toBeVisible();
  await expect(page.getByRole("heading", { name: "Landing spots" })).toBeVisible();

  await page.click("#replay-tab");
  await expect(page).toHaveURL(/\/games\/sample\/replay$/);
  await expect(page.locator("#replay-canvas")).toBeVisible();
  await page.getByRole("button", { name: "Overhead" }).click();
  const play = page.locator("#replay-play");
  await play.click();
  await expect(play).toHaveAttribute("aria-pressed", "true");
  await expect.poll(async () => Number(await page.locator("#replay-progress").inputValue())).toBeGreaterThan(0);
  await play.click();
  await expect(play).toHaveAttribute("aria-pressed", "false");

  await page.click("#coaching-tab");
  await expect(page).toHaveURL(/\/games\/sample\/coaching$/);
  await expect(page.getByRole("heading", { name: /A focus for your next game/ })).toBeVisible();
  await page.getByRole("button", { name: "What should I practice next?" }).click();
  await expect(page.getByText("What should I practice next?").last()).toBeVisible();

  await page.click("#overview-tab");
  await expect(page).toHaveURL(/\/games\/sample$/);
  await settle(page);
  expect(problems).toEqual([]);
});

test("every screen is free of serious accessibility violations", async ({ page }) => {
  await signIn(page);
  const found = { games: await seriousAccessibilityViolations(page) };
  await page.getByRole("link", { name: /Explore the sample game/ }).click();
  await expect(page.getByRole("heading", { name: "Landing spots" })).toBeVisible();
  found.overview = await seriousAccessibilityViolations(page);
  await page.click("#replay-tab");
  await expect(page.locator("#replay-canvas")).toBeVisible();
  found.replay = await seriousAccessibilityViolations(page);
  await page.click("#coaching-tab");
  await expect(page.getByRole("heading", { name: /A focus for your next game/ })).toBeVisible();
  found.coaching = await seriousAccessibilityViolations(page);
  await page.goto("/account");
  found.account = await seriousAccessibilityViolations(page);
  expect(found).toEqual({ games: [], overview: [], replay: [], coaching: [], account: [] });
});

test("phone-width screens don't scroll sideways", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await signIn(page);
  // The account chip shows only initials here; its name must still reach screen readers.
  await expect(page.getByRole("link", { name: `Account: ${player.name} On this computer` })).toBeVisible();
  for (const path of ["/games", "/games/sample", "/games/sample/replay", "/games/sample/coaching", "/account"]) {
    await page.goto(path);
    await settle(page);
    const overflow = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
    expect(overflow, path).toBeLessThanOrEqual(0);
  }
});
