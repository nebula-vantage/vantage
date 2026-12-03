// Weekly metrics on a small hand-worked history. Today is Tuesday Dec 1, 2026, so this week
// (Nov 30) isn't over and the last whole week is Nov 23.
import assert from "node:assert/strict";
import { test } from "node:test";
import { computeDashboard, weekStart, dayNumber, dayString } from "../metrics.mjs";

/** @import { UserFacts } from "../metrics.mjs" */

const days = {
  A: ["2026-11-02", "2026-11-09", "2026-11-24", "2026-12-01"], // new Nov 2, back Nov 9, away 2 weeks, back
  B: ["2026-10-05", "2026-11-25"], // away 7 weeks, then back
  C: ["2026-11-30"], // new this week
  D: ["2026-11-16", "2026-11-18", "2026-11-27"], // new Nov 16, back the next week
};
const rows = Object.entries(days).flatMap(([user, list]) => list.map((day) => ({ user, day })));
/** @param {keyof typeof days} user @param {Partial<UserFacts>} [extra] */
const fact = (user, extra = {}) => ({
  user, firstAt: `${days[user][0]}T15:00:00Z`, lastAt: `${days[user].at(-1)}T15:00:00Z`, sessions: 1,
  sessionsWeek: 0, analyses: 0, addedGames: 0, account: true, version: "0.3.1 (7)", device: "iPhone 17 Pro",
  os: "iOS 26.1", ...extra,
});
const users = [fact("A", { analyses: 2, addedGames: 2, sessionsWeek: 2 }), fact("B", { sessionsWeek: 1 }), fact("C", { account: false, sessionsWeek: 1 }), fact("D", { addedGames: 1, sessionsWeek: 1 })];
const features = [
  { name: "game_opened", user: "A", day: "2026-11-24", uses: 2 },
  { name: "game_opened", user: "A", day: "2026-12-01", uses: 1 },
  { name: "game_opened", user: "D", day: "2026-11-18", uses: 1 },
  { name: "game_opened", user: "D", day: "2026-11-27", uses: 1 },
  { name: "game_opened", user: "B", day: "2026-11-25", uses: 1 },
  { name: "session_start", user: "A", day: "2026-12-01", uses: 3 }, // the app opening isn't a feature
];
const r = computeDashboard({ rows, users, features, sessionLengths: [60, 240, 120], today: "2026-12-01", weeks: 8 });
/** @param {string} w  A Monday shown */
const week = (w) => {
  const found = r.weekly.find((x) => x.week === w);
  assert.ok(found, `no week of ${w}`);
  return found;
};

test("weeks start on Monday", () => {
  assert.equal(dayString(weekStart(dayNumber("2026-12-01"))), "2026-11-30");
  assert.equal(dayString(weekStart(dayNumber("2026-11-29"))), "2026-11-23"); // a Sunday
});

test("weekly states: new, current, reactivated after weeks away, resurrected after more than 4", () => {
  assert.deepEqual(week("2026-11-02"), { week: "2026-11-02", partial: false, new: 1, current: 0, reactivated: 0, resurrected: 0, total: 1 });
  assert.equal(week("2026-11-09").current, 1);
  assert.equal(week("2026-11-16").new, 1);
  const nov23 = week("2026-11-23");
  assert.deepEqual([nov23.current, nov23.reactivated, nov23.resurrected, nov23.total], [1, 1, 1, 3]);
  const nov30 = week("2026-11-30");
  assert.deepEqual([nov30.partial, nov30.new, nov30.current, nov30.total], [true, 1, 1, 2]);
  assert.equal(r.weekly.length, 8);
});

test("WAU, MAU, stickiness, week-over-week retention", () => {
  assert.equal(r.kpis.wau, 4);
  assert.equal(r.kpis.wauBefore, 2);
  assert.equal(r.kpis.mau, 4);
  assert.equal(r.kpis.stickiness, 1);
  assert.deepEqual(r.kpis.weeklyRetention, { rate: 1, of: 1, week: "2026-11-23" }); // D, Nov 16 to Nov 23
  assert.equal(r.kpis.installs, 4);
  assert.equal(r.kpis.installsThisWeek, 1); // only C first opened it in the last 7 days
});

test("Wn retention counts only weeks that are over", () => {
  const [w1, w2, w4, w8] = r.retention;
  assert.deepEqual(w1, { n: 1, of: 3, exact: 2 / 3, onOrAfter: 1 }); // A and D back; C too new
  assert.deepEqual(w2, { n: 2, of: 2, exact: 0, onOrAfter: 1 });
  assert.deepEqual(w4, { n: 4, of: 1, exact: 0, onOrAfter: 1 }); // only B is old enough
  assert.deepEqual(w8, { n: 8, of: 0, exact: null, onOrAfter: null });
  assert.deepEqual(r.cohorts.map((c) => [c.week, c.people, c.w1, c.w2, c.w4, c.w8]), [
    ["2026-11-30", 1, null, null, null, null],
    ["2026-11-16", 1, 1, null, null, null],
    ["2026-11-02", 1, 1, 0, null, null],
    ["2026-10-05", 1, 0, 0, 0, null],
  ]);
});

test("growth accounting and quick ratio use whole weeks", () => {
  const g = Object.fromEntries(r.growth.map((w) => [w.week, w]));
  assert.deepEqual([g["2026-11-23"].new, g["2026-11-23"].retained, g["2026-11-23"].resurrected, g["2026-11-23"].churned], [0, 1, 2, -0]);
  assert.deepEqual([g["2026-11-30"].new, g["2026-11-30"].retained, g["2026-11-30"].churned, g["2026-11-30"].partial], [1, 1, -2, true]);
  assert.equal(r.kpis.quickRatio, null); // nobody churned in the week of Nov 23
  assert.equal(r.kpis.quickRatioWeek, "2026-11-23");
});

test("weeks active in the last 4 seven-day stretches", () => {
  assert.deepEqual(r.weeksUsed4.map((x) => x.people), [2, 0, 2, 0]); // B and C 1; A and D 3
  assert.equal(r.weeksUsed8.reduce((n, x) => n + x.people, 0), 4);
});

test("funnel overall and by install week", () => {
  assert.deepEqual(r.funnel, { installs: 4, account: 3, added: 2, analyzed: 1, returned: 3 });
  assert.deepEqual(r.funnelByWeek.map((w) => [w.week, w.installs, w.returned]), [
    ["2026-11-30", 1, 0],
    ["2026-11-16", 1, 1],
    ["2026-11-02", 1, 1],
  ]); // Oct 5 is before the 8 weeks shown
});

test("features: share of WAU, uses, used again the next week, weekly series", () => {
  assert.equal(r.features.length, 1); // session_start isn't a feature
  const [opened] = r.features;
  assert.equal(opened.name, "game_opened");
  assert.deepEqual([opened.people, opened.uses, opened.shareOfWau], [3, 3, 3 / 4]);
  assert.deepEqual(opened.again, { rate: 1, of: 1 }); // D: Nov 16, again Nov 23
  const byWeek = Object.fromEntries(opened.weekly.map((w) => [w.week, [w.people, w.uses]]));
  assert.deepEqual([byWeek["2026-11-16"], byWeek["2026-11-23"], byWeek["2026-11-30"]], [[1, 1], [3, 4], [1, 1]]);
});

test("sessions per person and median session length", () => {
  assert.equal(r.kpis.sessionsPerPerson, 5 / 4);
  assert.equal(r.kpis.medianSession, 120);
});
