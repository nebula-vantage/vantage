// The server end to end on a throwaway database: the ingest key, keeping a resent event once,
// leaving out Debug and Simulator builds, and the password in front of the dashboard.
import assert from "node:assert/strict";
import { once } from "node:events";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after, before, test } from "node:test";
import { createApp } from "../server.mjs";

/** @import { AddressInfo } from "node:net" */
/** @import { Dashboard } from "../metrics.mjs" */

const folder = mkdtempSync(join(tmpdir(), "vantage-rollout-"));
const app = createApp({ dbPath: join(folder, "rollout.db"), ingestKey: "test-key", password: "test-password" });
/** @type {string} */
let base;
before(async () => {
  app.server.listen(0, "127.0.0.1");
  await once(app.server, "listening");
  const { port } = /** @type {AddressInfo} */ (app.server.address());
  base = `http://127.0.0.1:${port}`;
});
after(() => {
  app.server.close();
  app.store.close();
  rmSync(folder, { recursive: true, force: true });
});

/** @param {string} id @param {object} [extra] */
const event = (id, extra = {}) => ({
  id, name: "session_start", ts: new Date().toISOString(), install_id: "phone-1", session_id: "s1",
  app_version: "0.3.1", build: "7", os_version: "iOS 26.1", device: "iPhone18,1", env: "testflight",
  props: { signed_in: "yes" }, ...extra,
});
/** @param {object[]} events @param {string | null} [key]  null sends none */
const ingest = (events, key = "test-key") =>
  fetch(`${base}/api/ingest`, {
    method: "POST",
    headers: { "content-type": "application/json", ...(key ? { "x-vantage-key": key } : {}) },
    body: JSON.stringify({ events }),
  });

test("ingest refuses a missing or wrong key", async () => {
  assert.equal((await ingest([event("a")], null)).status, 401);
  assert.equal((await ingest([event("a")], "nope")).status, 401);
});

test("ingest keeps each event once and leaves out test builds", async () => {
  const first = await ingest([event("e1"), event("e1"), event("e2", { name: "game_opened" }), event("d1", { env: "debug" }), event("bad", { name: "Bad Name" })]);
  assert.equal(first.status, 200);
  assert.deepEqual(await first.json(), { accepted: 2, duplicates: 1, rejected: 1, ignored: 1 });
  const again = await ingest([event("e1"), event("e2", { name: "game_opened" })]);
  assert.deepEqual(await again.json(), { accepted: 0, duplicates: 2, rejected: 0, ignored: 0 });
});

test("the dashboard needs the password", async () => {
  assert.equal((await fetch(`${base}/api/dashboard`)).status, 401);
  const page = await fetch(`${base}/`, { redirect: "manual" });
  assert.equal(page.status, 303);
  assert.equal(page.headers.get("location"), "/login");
  const wrong = await fetch(`${base}/login`, { method: "POST", body: new URLSearchParams({ password: "guess" }), redirect: "manual" });
  assert.equal(wrong.headers.get("location"), "/login?wrong=1");
  assert.equal(wrong.headers.get("set-cookie"), null);
});

test("signed in, the dashboard shows the kept events", async () => {
  const login = await fetch(`${base}/login`, { method: "POST", body: new URLSearchParams({ password: "test-password" }), redirect: "manual" });
  assert.equal(login.headers.get("location"), "/");
  const setCookie = login.headers.get("set-cookie");
  assert.ok(setCookie, "signing in sets the session cookie");
  const cookie = setCookie.split(";")[0];
  const response = await fetch(`${base}/api/dashboard?weeks=8`, { headers: { cookie } });
  assert.equal(response.status, 200);
  const data = /** @type {Dashboard} */ (await response.json());
  assert.equal(data.kpis.installs, 1);
  assert.equal(data.kpis.wau, 1);
  assert.equal(data.funnel.account, 1); // signed in, from the session's props
  assert.equal(data.users[0].device, "iPhone 17 Pro");
  assert.deepEqual(data.features.map((f) => [f.name, f.people, f.uses]), [["game_opened", 1, 1]]);
  assert.equal((await fetch(`${base}/`, { headers: { cookie } })).status, 200);
});

test("a test phone's events can be removed", () => {
  assert.equal(app.store.deleteInstall("phone-1"), 2);
  assert.equal(app.store.userDays().length, 0);
});
