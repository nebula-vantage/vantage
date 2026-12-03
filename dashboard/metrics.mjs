// The dashboard's numbers, by week: people play pickleball a few times a week at most, so a week
// is the unit, not a day. Someone is active on a day they opened the app; weeks run Monday to
// Sunday in Toronto. WAU and MAU count people active in the last 7 and 28 days. Wn retention is
// the share of an install week's people who were back in the nth week after it, counted only for
// weeks that are over. The weekly states follow the growth model Blob's own retention page uses.

/** @typedef {{ user: string, day: string }} UserDay  One install active on one Toronto day. */
/**
 * @typedef {{ user: string, firstAt: string, lastAt: string, sessions: number, sessionsWeek: number,
 *   analyses: number, addedGames: number, account: boolean, version: string, device: string,
 *   os: string }} UserFacts  What the events say about one install, over all time.
 */
/** @typedef {{ name: string, user: string, day: string, uses: number }} FeatureDay */
/**
 * @typedef {{ week: string, partial: boolean, people: number, w1: number | null, w2: number | null,
 *   w4: number | null, w8: number | null }} CohortRow  An install week's people, and the share back
 *   in each of the RETENTION_WEEKS weeks after it, null until that week is over.
 */

export const STATES = ["new", "current", "reactivated", "resurrected"];
/** Events that say the app opened or closed, not that a feature was used. */
export const LIFECYCLE = ["first_open", "session_start", "app_backgrounded"];

const DAY_MS = 86_400_000;
/** Day 0 is 1970-01-01. @param {string} day  YYYY-MM-DD */
export const dayNumber = (day) => {
  const [y, m, d] = day.split("-").map(Number);
  return Math.round(Date.UTC(y, m - 1, d) / DAY_MS);
};
/** @param {number} n  A day number */
export const dayString = (n) => new Date(n * DAY_MS).toISOString().slice(0, 10);
/** The local calendar day of `at` in `timeZone`, as YYYY-MM-DD. @param {Date} at @param {string} timeZone */
export const localDay = (at, timeZone) =>
  new Intl.DateTimeFormat("en-CA", { timeZone, year: "numeric", month: "2-digit", day: "2-digit" }).format(at);
/** The Monday that starts the week of day number `d` (day 0, 1970-01-01, was a Thursday). @param {number} d */
export const weekStart = (d) => d - ((d + 3) % 7);
/** @param {number} from @param {number} to */
const span = (from, to) => Array.from({ length: Math.max(0, to - from + 1) }, (_, i) => from + i);
/** @param {number} part @param {number} of */
const share = (part, of) => (of ? part / of : null);
/** @param {number[]} values */
const median = (values) => {
  if (!values.length) return null;
  const sorted = [...values].sort((a, b) => a - b);
  const mid = sorted.length >> 1;
  return sorted.length % 2 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
};
/** The Wn columns of the retention chart and the install-week table. */
export const RETENTION_WEEKS = [1, 2, 4, 8];
/**
 * What `map` holds for `key`, added with `make()` the first time.
 * @template K, V
 * @param {Map<K, V>} map
 * @param {K} key
 * @param {() => V} make
 */
const entry = (map, key, make) => {
  let value = map.get(key);
  if (value === undefined) map.set(key, (value = make()));
  return value;
};

/** @typedef {ReturnType<typeof computeDashboard>} Dashboard  What /api/dashboard answers, with lastEventAt. */

/**
 * @param {{ rows: UserDay[], users: UserFacts[], features: FeatureDay[], sessionLengths: number[],
 *   today: string, weeks: number }} input
 */
export function computeDashboard(input) {
  const T = dayNumber(input.today);
  const W0 = weekStart(T); // this week's Monday; this week isn't over
  const lastWhole = W0 - 7; // the last week that is
  const firstShown = W0 - (input.weeks - 1) * 7;
  /** @type {number[]} */
  const shownWeeks = [];
  for (let w = firstShown; w <= W0; w += 7) shownWeeks.push(w);

  /** @type {Map<string, number[]>} each install's active days, sorted */
  const byUser = new Map();
  /** @type {Map<number, Set<string>>} */
  const byDay = new Map();
  for (const row of input.rows) {
    const d = dayNumber(row.day);
    if (d > T) continue;
    entry(byUser, row.user, () => []).push(d);
    entry(byDay, d, () => new Set()).add(row.user);
  }
  /** @type {Map<string, number[]>} each install's active weeks (Mondays), sorted */
  const weeksOf = new Map();
  /** @type {Map<number, Set<string>>} */
  const byWeek = new Map();
  for (const [user, days] of byUser) {
    days.sort((a, b) => a - b);
    const weeks = [...new Set(days.map(weekStart))];
    weeksOf.set(user, weeks);
    for (const w of weeks) entry(byWeek, w, () => new Set()).add(user);
  }
  /** @param {string} user  An install in these maps, so active in at least one week. */
  const activeWeeks = (user) => weeksOf.get(user) ?? [];
  /** @param {string} user @param {number} w */
  const inWeek = (user, w) => byWeek.get(w)?.has(user) ?? false;
  /** @param {number} from @param {number} to */
  const activeIn = (from, to) => {
    /** @type {Set<string>} */
    const people = new Set();
    for (const d of span(from, to)) for (const user of byDay.get(d) ?? []) people.add(user);
    return people;
  };

  // A person's state in a week they were active: new in their first week; current if they were
  // active the week before; reactivated after 1 to 3 weeks away; resurrected after longer.
  /** @param {string} user @param {number} w @returns {"new" | "current" | "reactivated" | "resurrected"} */
  const stateIn = (user, w) => {
    const weeks = activeWeeks(user);
    if (weeks[0] === w) return "new";
    let previous = weeks[0];
    for (const x of weeks) {
      if (x >= w) break;
      previous = x;
    }
    const gap = (w - previous) / 7;
    return gap <= 1 ? "current" : gap <= 4 ? "reactivated" : "resurrected";
  };

  const weekly = shownWeeks.map((w) => {
    const counts = { new: 0, current: 0, reactivated: 0, resurrected: 0 };
    for (const user of byWeek.get(w) ?? []) counts[stateIn(user, w)]++;
    return { week: dayString(w), partial: w === W0, ...counts, total: byWeek.get(w)?.size ?? 0 };
  });
  const daily = span(firstShown, T).map((d) => ({ day: dayString(d), people: byDay.get(d)?.size ?? 0 }));

  // Install weeks (cohorts) and their Wn retention, newest first.
  /** @type {Map<number, string[]>} */
  const cohortsMap = new Map();
  for (const [user, weeks] of weeksOf) entry(cohortsMap, weeks[0], () => []).push(user);
  const cohortWeeks = [...cohortsMap.keys()].sort((a, b) => b - a);
  /** @param {number} c  An install week, so one with members. */
  const membersOf = (c) => cohortsMap.get(c) ?? [];
  const cohorts = cohortWeeks.slice(0, 26).map((c) => {
    const members = membersOf(c);
    /** @type {Record<string, string | boolean | number | null>} */
    const row = { week: dayString(c), partial: c === W0, people: members.length };
    for (const n of RETENTION_WEEKS) {
      const target = c + 7 * n;
      row[`w${n}`] = target > lastWhole ? null : share(members.filter((u) => inWeek(u, target)).length, members.length);
    }
    return /** @type {CohortRow} */ (row);
  });
  const retention = RETENTION_WEEKS.map((n) => {
    let of = 0;
    let exact = 0;
    let onOrAfter = 0;
    for (const c of cohortWeeks) {
      const target = c + 7 * n;
      if (target > lastWhole) continue;
      for (const user of membersOf(c)) {
        of++;
        if (inWeek(user, target)) exact++;
        if (activeWeeks(user).some((w) => w >= target && w <= lastWhole)) onOrAfter++;
      }
    }
    return { n, of, exact: share(exact, of), onOrAfter: share(onOrAfter, of) };
  });

  // Growth accounting by week: new, retained from the week before, resurrected from earlier, and
  // churned (active the week before, not this one).
  const growth = shownWeeks.map((w) => {
    const now = byWeek.get(w) ?? new Set();
    const before = byWeek.get(w - 7) ?? new Set();
    let made = 0;
    let retained = 0;
    let resurrected = 0;
    for (const user of now) {
      if (activeWeeks(user)[0] === w) made++;
      else if (before.has(user)) retained++;
      else resurrected++;
    }
    let churned = 0;
    for (const user of before) if (!now.has(user)) churned++;
    return { week: dayString(w), partial: w === W0, new: made, retained, resurrected, churned: -churned };
  });
  // The last whole week anyone was active in, or the one after, for the quick ratio.
  const lastWholeWeek = [...growth].reverse().find((w) => !w.partial && (w.new || w.retained || w.resurrected || w.churned));
  const quickRatio =
    lastWholeWeek && lastWholeWeek.churned < 0
      ? (lastWholeWeek.new + lastWholeWeek.resurrected) / -lastWholeWeek.churned
      : null;

  // Weeks active in the last 4 or 8: of the 7-day stretches ending today, how many each person used.
  /** @param {number} count */
  const weeksUsed = (count) => {
    const people = Array.from({ length: count }, () => 0);
    for (const days of byUser.values()) {
      let used = 0;
      for (let k = 0; k < count; k++) {
        const end = T - 7 * k;
        if (days.some((d) => d > end - 7 && d <= end)) used++;
      }
      if (used) people[used - 1]++;
    }
    return people.map((n, i) => ({ weeks: i + 1, people: n }));
  };

  const facts = new Map(input.users.map((u) => [u.user, u]));
  /** @param {string[]} members */
  const reached = (members) => ({
    installs: members.length,
    account: members.filter((u) => facts.get(u)?.account).length,
    added: members.filter((u) => (facts.get(u)?.addedGames ?? 0) > 0).length,
    analyzed: members.filter((u) => (facts.get(u)?.analyses ?? 0) > 0).length,
    returned: members.filter((u) => activeWeeks(u).length > 1).length,
  });
  const everyone = [...byUser.keys()];
  const overall = reached(everyone);
  const funnelByWeek = cohortWeeks
    .filter((c) => c >= firstShown)
    .map((c) => ({ week: dayString(c), partial: c === W0, ...reached(membersOf(c)) }));

  const firstDays = [...byUser.values()].map((days) => days[0]);
  const installsByWeek = shownWeeks.map((w) => ({
    week: dayString(w),
    partial: w === W0,
    new: firstDays.filter((f) => f >= w && f <= w + 6).length,
    total: firstDays.filter((f) => f <= Math.min(w + 6, T)).length,
  }));

  const wau = activeIn(T - 6, T);
  const wauBefore = activeIn(T - 13, T - 7).size;
  const mau = activeIn(T - 27, T).size;
  const prior = byWeek.get(lastWhole - 7) ?? new Set();
  const kept = [...prior].filter((u) => inWeek(u, lastWhole)).length;
  const sessionsWeek = input.users.reduce((sum, u) => sum + (u.sessionsWeek ?? 0), 0);

  const features = featureUsage(input.features, { T, W0, shownWeeks, wau: wau.size });

  const people = [...byUser].map(([user, days]) => {
    const last = days[days.length - 1];
    const fact = facts.get(user);
    return {
      user,
      firstAt: fact?.firstAt ?? dayString(days[0]),
      lastAt: fact?.lastAt ?? dayString(last),
      weeksActive: activeWeeks(user).length,
      sessions: fact?.sessions ?? 0,
      analyses: fact?.analyses ?? 0,
      version: fact?.version ?? "",
      device: fact?.device ?? "",
      os: fact?.os ?? "",
      status: last > T - 7 ? "Active this week" : last > T - 28 ? "Active this month" : "Lapsed",
    };
  });
  people.sort((a, b) => (a.lastAt < b.lastAt ? 1 : a.lastAt > b.lastAt ? -1 : 0));

  /** @param {"version" | "device" | "os"} key */
  const tally = (key) => {
    /** @type {Map<string, number>} */
    const counts = new Map();
    for (const p of people) counts.set(p[key] || "Unknown", (counts.get(p[key] || "Unknown") ?? 0) + 1);
    return [...counts].map(([name, n]) => ({ name, people: n })).sort((a, b) => b.people - a.people);
  };

  return {
    today: input.today,
    firstWeek: dayString(firstShown),
    kpis: {
      wau: wau.size,
      wauBefore,
      mau,
      stickiness: share(wau.size, mau),
      weeklyRetention: { rate: share(kept, prior.size), of: prior.size, week: dayString(lastWhole) },
      installs: everyone.length,
      installsThisWeek: firstDays.filter((f) => f > T - 7).length,
      activated: overall.analyzed,
      activation: share(overall.analyzed, everyone.length),
      w1: { rate: retention[0].exact, of: retention[0].of },
      w4: { rate: retention[2].exact, of: retention[2].of },
      quickRatio,
      quickRatioWeek: lastWholeWeek?.week ?? null,
      sessionsPerPerson: share(sessionsWeek, wau.size),
      medianSession: median(input.sessionLengths),
    },
    weekly,
    daily,
    retention,
    cohorts,
    weeksUsed4: weeksUsed(4),
    weeksUsed8: weeksUsed(8),
    growth,
    installsByWeek,
    funnel: overall,
    funnelByWeek,
    features,
    users: people,
    builds: tally("version"),
    devices: tally("device"),
    systems: tally("os"),
  };
}

/**
 * Each feature (an event that isn't the app opening or closing), by week: how many people used it
 * and how often, its share of the last 7 days' active people, and how many of those who used it in
 * one week used it again the next, over the last four whole weeks.
 * @param {FeatureDay[]} rows
 * @param {{ T: number, W0: number, shownWeeks: number[], wau: number }} weeks  Today's day number,
 *   this week's Monday, the Mondays shown, and WAU.
 */
function featureUsage(rows, { T, W0, shownWeeks, wau }) {
  /** @type {Map<string, { weeks: Map<number, Map<string, number>>, recentPeople: Set<string>, recentUses: number }>} */
  const byName = new Map();
  for (const row of rows) {
    if (LIFECYCLE.includes(row.name)) continue;
    const d = dayNumber(row.day);
    if (d > T) continue;
    const feature = entry(byName, row.name, () => ({ weeks: new Map(), recentPeople: new Set(), recentUses: 0 }));
    const week = entry(feature.weeks, weekStart(d), () => new Map());
    week.set(row.user, (week.get(row.user) ?? 0) + row.uses);
    if (d > T - 7) {
      feature.recentPeople.add(row.user);
      feature.recentUses += row.uses;
    }
  }
  return [...byName]
    .map(([name, f]) => {
      let again = 0;
      let of = 0;
      for (let w = W0 - 35; w <= W0 - 14; w += 7) {
        const used = f.weeks.get(w);
        if (!used) continue;
        const next = f.weeks.get(w + 7);
        for (const user of used.keys()) {
          of++;
          if (next?.has(user)) again++;
        }
      }
      return {
        name,
        people: f.recentPeople.size,
        uses: f.recentUses,
        shareOfWau: share(f.recentPeople.size, wau),
        again: { rate: share(again, of), of },
        weekly: shownWeeks.map((w) => {
          const week = f.weeks.get(w);
          let uses = 0;
          for (const n of week?.values() ?? []) uses += n;
          return { week: dayString(w), partial: w === W0, people: week?.size ?? 0, uses };
        }),
      };
    })
    .sort((a, b) => b.people - a.people || b.uses - a.uses || a.name.localeCompare(b.name));
}
