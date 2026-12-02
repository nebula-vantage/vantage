// The events, in one SQLite file (on the Fly volume in production). An event's own ID is its key,
// so a batch the app sends again is kept once, even when two copies arrive together.
import { mkdirSync } from "node:fs";
import { dirname } from "node:path";
import { DatabaseSync } from "node:sqlite";
import { LIFECYCLE } from "./metrics.mjs";

/** @import { FeatureDay, UserDay } from "./metrics.mjs" */
/**
 * @typedef {{ event_id: string, name: string, install_id: string, session_id: string,
 *   occurred_at: string, day: string, env: string, app_version: string, build: string,
 *   os_version: string, device: string, duration_s: number | null, props: string,
 *   received_at: string }} EventRecord  One event as the events table keeps it.
 */
/**
 * @typedef {{ user: string, firstAt: string, lastAt: string, sessions: number,
 *   sessionsWeek: number, analyses: number, addedGames: number, account: number,
 *   appVersion: string, build: string, device: string, os: string }} UserRow
 *   One install's facts from userFacts(): counts, `account` 0 or 1, and its latest event's phone.
 */

/** @type {(keyof EventRecord)[]} */
const COLUMNS = [
  "event_id", "name", "install_id", "session_id", "occurred_at", "day", "env", "app_version", "build",
  "os_version", "device", "duration_s", "props", "received_at",
];

/** @param {string} path  The SQLite file, or ":memory:". */
export function openStore(path) {
  if (path !== ":memory:") mkdirSync(dirname(path), { recursive: true });
  const db = new DatabaseSync(path);
  db.exec(`
    PRAGMA journal_mode = WAL;
    PRAGMA synchronous = NORMAL;
    PRAGMA busy_timeout = 5000;
    CREATE TABLE IF NOT EXISTS events (
      event_id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      install_id TEXT NOT NULL,
      session_id TEXT NOT NULL DEFAULT '',
      occurred_at TEXT NOT NULL,
      day TEXT NOT NULL,
      env TEXT NOT NULL,
      app_version TEXT NOT NULL DEFAULT '',
      build TEXT NOT NULL DEFAULT '',
      os_version TEXT NOT NULL DEFAULT '',
      device TEXT NOT NULL DEFAULT '',
      duration_s REAL,
      props TEXT NOT NULL DEFAULT '',
      received_at TEXT NOT NULL
    );
    CREATE INDEX IF NOT EXISTS events_install_day ON events (install_id, day);
    CREATE INDEX IF NOT EXISTS events_name_day ON events (name, day);
  `);
  const insert = db.prepare(
    `INSERT OR IGNORE INTO events (${COLUMNS.join(", ")}) VALUES (${COLUMNS.map(() => "?").join(", ")})`,
  );
  const lifecycle = LIFECYCLE.map((n) => `'${n}'`).join(", ");

  return {
    /**
     * Adds the events not already here; answers how many it added.
     * @param {EventRecord[]} records
     */
    insertEvents(records) {
      let added = 0;
      db.exec("BEGIN");
      try {
        for (const r of records) added += Number(insert.run(...COLUMNS.map((c) => r[c] ?? null)).changes);
        db.exec("COMMIT");
      } catch (error) {
        db.exec("ROLLBACK");
        throw error;
      }
      return added;
    },
    /** Each install and each day it was active. */
    userDays() {
      const rows = db.prepare("SELECT install_id AS user, day FROM events GROUP BY install_id, day").all();
      return /** @type {UserDay[]} */ (rows);
    },
    /**
     * One row per install; `recent` is the first day of the last 7, for its sessions this week.
     * @param {string} recent
     */
    userFacts(recent) {
      const rows = db
        .prepare(
          `SELECT e.install_id AS user, min(e.occurred_at) AS firstAt, max(e.occurred_at) AS lastAt,
             sum(e.name = 'session_start') AS sessions,
             sum(e.name = 'session_start' AND e.day >= :recent) AS sessionsWeek,
             sum(e.name = 'analysis_completed') AS analyses,
             sum(e.name IN ('game_import_started', 'recording_saved')) AS addedGames,
             max(e.name IN ('account_created', 'signed_in')
                 OR (e.name = 'session_start' AND e.props LIKE '%"signed_in":"yes"%')) AS account,
             l.app_version AS appVersion, l.build AS build, l.device AS device, l.os_version AS os
           FROM events e
           JOIN (SELECT install_id, app_version, build, device, os_version,
                   row_number() OVER (PARTITION BY install_id ORDER BY occurred_at DESC) AS latest
                 FROM events) l ON l.install_id = e.install_id AND l.latest = 1
           GROUP BY e.install_id`,
        )
        .all({ recent });
      return /** @type {UserRow[]} */ (rows);
    },
    /** How many times each install used each feature on each day. */
    featureDays() {
      const rows = db
        .prepare(
          `SELECT name, install_id AS user, day, count(*) AS uses FROM events
           WHERE name NOT IN (${lifecycle}) GROUP BY name, install_id, day`,
        )
        .all();
      return /** @type {FeatureDay[]} */ (rows);
    },
    /**
     * Each session's length since `since`: its visits (time in front) added up.
     * @param {string} since
     */
    sessionLengths(since) {
      return db
        .prepare(
          `SELECT sum(duration_s) AS total FROM events
           WHERE name = 'app_backgrounded' AND duration_s > 0 AND day >= ? GROUP BY session_id`,
        )
        .all(since)
        .map((r) => Number(r.total));
    },
    lastEventAt() {
      const at = db.prepare("SELECT max(occurred_at) AS at FROM events").get()?.at ?? null;
      return /** @type {string | null} */ (at);
    },
    /**
     * Removes every event of one install (a test phone); answers how many.
     * @param {string} installId
     */
    deleteInstall(installId) {
      return Number(db.prepare("DELETE FROM events WHERE install_id = ?").run(installId).changes);
    },
    close() {
      db.close();
    },
  };
}
