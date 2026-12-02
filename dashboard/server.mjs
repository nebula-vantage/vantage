// Vantage rollout: takes the iPhone app's anonymous usage events (POST /api/ingest, with the
// INGEST_KEY) and serves the weekly dashboard behind one shared password (DASHBOARD_PASSWORD).
import { readFile } from "node:fs/promises";
import { createServer } from "node:http";
import { extname, join, normalize, sep } from "node:path";
import { fileURLToPath } from "node:url";
import { loginThrottle, sameSecret, sessionCookie, signedIn, signOutCookie } from "./auth.mjs";
import { computeDashboard, dayNumber, dayString, localDay, weekStart } from "./metrics.mjs";
import { openStore } from "./store.mjs";

/** @import { IncomingMessage, ServerResponse } from "node:http" */
/** @import { EventRecord } from "./store.mjs" */

const TIME_ZONE = "America/Toronto";
/** Builds people use. Debug and Simulator builds are the team's own testing and aren't kept. */
const KEPT_ENVS = ["testflight", "appstore"];
const TEST_ENVS = ["debug", "simulator"];
const PUBLIC = fileURLToPath(new URL("./public/", import.meta.url));
/** @type {Record<string, string>} */
const TYPES = { ".html": "text/html; charset=utf-8", ".js": "text/javascript; charset=utf-8", ".css": "text/css; charset=utf-8", ".svg": "image/svg+xml" };

/** @type {Record<string, string>} iPhones by the model identifier the app reports; others show as reported. */
const PHONES = {
  "iPhone12,1": "iPhone 11", "iPhone12,3": "iPhone 11 Pro", "iPhone12,5": "iPhone 11 Pro Max",
  "iPhone12,8": "iPhone SE (2nd generation)", "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12",
  "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max", "iPhone14,4": "iPhone 13 mini",
  "iPhone14,5": "iPhone 13", "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max",
  "iPhone14,6": "iPhone SE (3rd generation)", "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus",
  "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max", "iPhone15,4": "iPhone 15",
  "iPhone15,5": "iPhone 15 Plus", "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
  "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max", "iPhone17,3": "iPhone 16",
  "iPhone17,4": "iPhone 16 Plus", "iPhone17,5": "iPhone 16e", "iPhone18,1": "iPhone 17 Pro",
  "iPhone18,2": "iPhone 17 Pro Max", "iPhone18,3": "iPhone 17", "iPhone18,4": "iPhone Air",
};

/** @param {unknown} value @param {number} max */
const text = (value, max) => (typeof value === "string" ? value.slice(0, max) : "");

/**
 * @param {ServerResponse} res
 * @param {number} status
 * @param {string | Buffer | object} body  Text, a file, or what to send as JSON.
 * @param {Record<string, string>} [headers]
 */
function send(res, status, body, headers = {}) {
  const isText = typeof body === "string" || Buffer.isBuffer(body);
  res.writeHead(status, {
    "content-type": isText ? "text/plain; charset=utf-8" : "application/json",
    "cache-control": "no-store",
    "x-content-type-options": "nosniff",
    ...headers,
  });
  res.end(isText ? body : JSON.stringify(body));
}

/** @param {IncomingMessage} req @param {number} limit  Bytes, past which it throws a 413. */
async function readBody(req, limit) {
  const chunks = [];
  let size = 0;
  for await (const chunk of req) {
    size += chunk.length;
    if (size > limit) throw Object.assign(new Error("too large"), { status: 413 });
    chunks.push(chunk);
  }
  return Buffer.concat(chunks).toString("utf8");
}

/**
 * Checks each event and shapes it for the store: the problems are counted, not fatal.
 * @param {any[]} events  As the app sent them: JSON, so anything at all until checked here.
 * @param {number} now  Epoch milliseconds.
 */
export function prepareEvents(events, now) {
  /** @type {EventRecord[]} */
  const records = [];
  let rejected = 0;
  let ignored = 0;
  for (const raw of events) {
    const id = text(raw?.id, 64);
    const name = text(raw?.name, 48);
    const install = text(raw?.install_id, 64);
    const at = Date.parse(text(raw?.ts, 40));
    if (
      !id || !/^[a-z][a-z0-9_]*$/.test(name) || !install || !Number.isFinite(at) ||
      at < now - 45 * 86_400_000 || at > now + 86_400_000
    ) {
      rejected++;
      continue;
    }
    const env = text(raw.env, 16);
    if (TEST_ENVS.includes(env)) {
      ignored++;
      continue;
    }
    const when = new Date(Math.min(at, now));
    const duration = Number(raw.duration_s);
    records.push({
      event_id: id,
      name,
      install_id: install,
      session_id: text(raw.session_id, 64),
      occurred_at: when.toISOString(),
      day: localDay(when, TIME_ZONE),
      env: KEPT_ENVS.includes(env) ? env : "testflight",
      app_version: text(raw.app_version, 24),
      build: text(raw.build, 24),
      os_version: text(raw.os_version, 24),
      device: text(raw.device, 48),
      duration_s: raw.duration_s != null && Number.isFinite(duration) && duration >= 0 ? Math.min(duration, 86_400) : null,
      props: raw.props && typeof raw.props === "object" ? JSON.stringify(raw.props).slice(0, 2000) : "",
      received_at: new Date(now).toISOString(),
    });
  }
  return { records, rejected, ignored };
}

/**
 * The server and its store. Without an ingest key or a password, that half answers 503.
 * @param {{ dbPath: string, ingestKey?: string, password?: string, now?: () => Date }} options
 */
export function createApp({ dbPath, ingestKey, password, now = () => new Date() }) {
  const store = openStore(dbPath);
  const throttle = loginThrottle();

  /** @param {IncomingMessage} req @param {ServerResponse} res */
  async function ingest(req, res) {
    if (!ingestKey) return send(res, 503, { error: "The server has no INGEST_KEY." });
    if (!sameSecret(req.headers["x-vantage-key"], ingestKey)) return send(res, 401, { error: "Unknown key." });
    let body;
    try {
      body = JSON.parse(await readBody(req, 512 * 1024));
    } catch (error) {
      const { status } = /** @type {{ status?: number }} */ (error);
      return send(res, status ?? 400, { error: status ? "Send at most 512 KB." : "Send JSON." });
    }
    if (!Array.isArray(body?.events)) return send(res, 400, { error: "Send {events: [...]}." });
    if (body.events.length > 100) return send(res, 413, { error: "Send at most 100 events at once." });
    const { records, rejected, ignored } = prepareEvents(body.events, now().getTime());
    const accepted = records.length ? store.insertEvents(records) : 0;
    send(res, 200, { accepted, duplicates: records.length - accepted, rejected, ignored });
  }

  /** @param {URL} url */
  function dashboard(url) {
    const weeks = Math.min(Math.max(Math.round(Number(url.searchParams.get("weeks")) || 8), 4), 26);
    const today = localDay(now(), TIME_ZONE);
    const T = dayNumber(today);
    const users = store.userFacts(dayString(T - 6)).map((u) => ({
      user: u.user,
      firstAt: u.firstAt,
      lastAt: u.lastAt,
      sessions: Number(u.sessions),
      sessionsWeek: Number(u.sessionsWeek),
      analyses: Number(u.analyses),
      addedGames: Number(u.addedGames),
      account: Number(u.account) === 1,
      version: u.appVersion ? `${u.appVersion} (${u.build})` : "",
      device: u.device ? (PHONES[u.device] ?? u.device) : "",
      os: u.os ?? "",
    }));
    return {
      ...computeDashboard({
        rows: store.userDays(),
        users,
        features: store.featureDays().map((f) => ({ ...f, uses: Number(f.uses) })),
        sessionLengths: store.sessionLengths(dayString(weekStart(T) - (weeks - 1) * 7)),
        today,
        weeks,
      }),
      lastEventAt: store.lastEventAt(),
    };
  }

  /**
   * @param {IncomingMessage} req
   * @param {ServerResponse} res
   * @param {string} password  The team password: handle() only lets sign-in through when there is one.
   */
  async function login(req, res, password) {
    const address = String(req.headers["fly-client-ip"] ?? req.socket.remoteAddress ?? "");
    if (throttle.blocked(address)) return send(res, 303, "", { location: "/login?wait=1" });
    const form = new URLSearchParams(await readBody(req, 4096).catch(() => ""));
    if (!sameSecret(form.get("password") ?? "", password)) {
      throttle.failed(address);
      return send(res, 303, "", { location: "/login?wrong=1" });
    }
    throttle.succeeded(address);
    send(res, 303, "", { location: "/", "set-cookie": sessionCookie(password) });
  }

  /** @param {ServerResponse} res @param {string} name  A file in public/. */
  async function file(res, name, status = 200) {
    const path = normalize(join(PUBLIC, name));
    if (!path.startsWith(PUBLIC.endsWith(sep) ? PUBLIC : PUBLIC + sep)) return send(res, 404, "Not found");
    try {
      const body = await readFile(path);
      send(res, status, body, { "content-type": TYPES[extname(path)] ?? "application/octet-stream", "cache-control": "no-cache" });
    } catch {
      send(res, 404, "Not found");
    }
  }

  /** @param {IncomingMessage} req @param {ServerResponse} res */
  async function handle(req, res) {
    const url = new URL(req.url ?? "/", "http://localhost");
    const path = url.pathname;
    if (path === "/healthz") return send(res, 200, "ok");
    if (path === "/api/ingest") return req.method === "POST" ? ingest(req, res) : send(res, 405, { error: "POST events here." });
    if (path === "/login") {
      if (!password) return send(res, 503, "The server has no DASHBOARD_PASSWORD.");
      return req.method === "POST" ? login(req, res, password) : file(res, "login.html");
    }
    if (path === "/logout" && req.method === "POST") return send(res, 303, "", { location: "/login", "set-cookie": signOutCookie });
    const allowed = signedIn(req.headers.cookie, password);
    if (path === "/api/dashboard") return allowed ? send(res, 200, dashboard(url)) : send(res, 401, { error: "Sign in first." });
    if (path === "/" || path === "/index.html") return allowed ? file(res, "index.html") : send(res, 303, "", { location: "/login" });
    // The page's scripts and styles hold no data, so they load before sign-in too.
    if (/^\/[a-z0-9-]+\.(js|css|svg)$/.test(path)) return file(res, path.slice(1));
    send(res, 404, "Not found");
  }

  const server = createServer((req, res) => {
    handle(req, res).catch((error) => {
      console.error(error);
      if (!res.headersSent) send(res, 500, { error: "Something went wrong." });
    });
  });
  return { server, store };
}

// Run directly: `node server.mjs`, configured from the environment (Fly secrets in production).
if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  const { server } = createApp({
    dbPath: process.env.DB_PATH ?? "data/rollout.db",
    ingestKey: process.env.INGEST_KEY,
    password: process.env.DASHBOARD_PASSWORD,
  });
  const port = Number(process.env.PORT ?? 8080);
  server.listen(port, "0.0.0.0", () => console.log(`Vantage rollout on :${port}`));
}
