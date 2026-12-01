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

export const STATES = ["new", "current", "reactivated", "resurrected"];
/** Events that say the app opened or closed, not that a feature was used. */
export const LIFECYCLE = ["first_open", "session_start", "app_backgrounded"];

const DAY_MS = 86_400_000;
export const dayNumber = (day) => {
  const [y, m, d] = day.split("-").map(Number);
  return Math.round(Date.UTC(y, m - 1, d) / DAY_MS);
};
export const dayString = (n) => new Date(n * DAY_MS).toISOString().slice(0, 10);
/** The local calendar day of `at` in `timeZone`, as YYYY-MM-DD. */
export const localDay = (at, timeZone) =>
  new Intl.DateTimeFormat("en-CA", { timeZone, year: "numeric", month: "2-digit", day: "2-digit" }).format(at);
/** The Monday that starts the week of day number `d` (day 0, 1970-01-01, was a Thursday). */
export const weekStart = (d) => d - ((d + 3) % 7);
const span = (from, to) => Array.from({ length: Math.max(0, to - from + 1) }, (_, i) => from + i);
const share = (part, of) => (of ? part / of : null);
const median = (values) => {
  if (!values.length) return null;
  const sorted = [...values].sort((a, b) => a - b);
  const mid = sorted.length >> 1;
  return sorted.length % 2 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
};
/** The Wn columns of the retention chart and the install-week table. */
export const RETENTION_WEEKS = [1, 2, 4, 8];

/**
 * @param {{ rows: UserDay[], users: UserFacts[], features: FeatureDay[], sessionLengths: number[],
 *   today: string, weeks: number }} input
 */
export function computeDashboard(input) {
  const T = dayNumber(input.today);
  const W0 = weekStart(T); // this week's Monday; this week isn't over
  const lastWhole = W0 - 7; // the last week that is
  const firstShown = W0 - (input.weeks - 1) * 7;
  const shownWeeks = [];
  for (let w = firstShown; w <= W0; w += 7) shownWeeks.push(w);

  /** @type {Map<string, number[]>} each install's active days, sorted */
  const byUser = new Map();
  /** @type {Map<number, Set<string>>} */
  const byDay = new Map();
  for (const row of input.rows) {
    const d = dayNumber(row.day);
    if (d > T) continue;
    if (!byUser.has(row.user)) byUser.set(row.user, []);
    byUser.get(row.user).push(d);
    if (!byDay.has(d)) byDay.set(d, new Set());
    byDay.get(d).add(row.user);
  }
  /** @type {Map<string, number[]>} each install's active weeks (Mondays), sorted */
  const weeksOf = new Map();
  /** @type {Map<number, Set<string>>} */
  const byWeek = new Map();
  for (const [user, days] of byUser) {
    days.sort((a, b) => a - b);
    const weeks = [...new Set(days.map(weekStart))];
    weeksOf.set(user, weeks);
    for (const w of weeks) {
      if (!byWeek.has(w)) byWeek.set(w, new Set());
      byWeek.get(w).add(user);
    }
  }
  const inWeek = (user, w) => byWeek.get(w)?.has(user) ?? false;
  const activeIn = (from, to) => {
    const people = new Set();
    for (const d of span(from, to)) for (const user of byDay.get(d) ?? []) people.add(user);
    return people;
  };

  // A person's state in a week they were active: new in their first week; current if they were
  // active the week before; reactivated after 1 to 3 weeks away; resurrected after longer.
  const stateIn = (user, w) => {
    const weeks = weeksOf.get(user);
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
  for (const [user, weeks] of weeksOf) {
    if (!cohortsMap.has(weeks[0])) cohortsMap.set(weeks[0], []);
    cohortsMap.get(weeks[0]).push(user);
  }
  const cohortWeeks = [...cohortsMap.keys()].sort((a, b) => b - a);
  const cohorts = cohortWeeks.slice(0, 26).map((c) => {
    const members = cohortsMap.get(c);
    const row = { week: dayString(c), partial: c === W0, people: members.length };
    for (const n of RETENTION_WEEKS) {
      const target = c + 7 * n;
      row[`w${n}`] = target > lastWhole ? null : share(members.filter((u) => inWeek(u, target)).length, members.length);
    }
    return row;
  });
  const retention = RETENTION_WEEKS.map((n) => {
    let of = 0;
    let exact = 0;
    let onOrAfter = 0;
    for (const c of cohortWeeks) {
      const target = c + 7 * n;
      if (target > lastWhole) continue;
      for (const user of cohortsMap.get(c)) {
        of++;
        if (inWeek(user, target)) exact++;
        if (weeksOf.get(user).some((w) => w >= target && w <= lastWhole)) onOrAfter++;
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
      if (weeksOf.get(user)[0] === w) made++;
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
  const reached = (members) => ({
    installs: members.length,
    account: members.filter((u) => facts.get(u)?.account).length,
    added: members.filter((u) => (facts.get(u)?.addedGames ?? 0) > 0).length,
    analyzed: members.filter((u) => (facts.get(u)?.analyses ?? 0) > 0).length,
    returned: members.filter((u) => weeksOf.get(u).length > 1).length,
  });
  const everyone = [...byUser.keys()];
  const overall = reached(everyone);
  const funnelByWeek = cohortWeeks
    .filter((c) => c >= firstShown)
    .map((c) => ({ week: dayString(c), partial: c === W0, ...reached(cohortsMap.get(c)) }));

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

  const people = everyone.map((user) => {
    const days = byUser.get(user);
    const last = days[days.length - 1];
    const fact = facts.get(user);
    return {
      user,
      firstAt: fact?.firstAt ?? dayString(days[0]),
      lastAt: fact?.lastAt ?? dayString(last),
      weeksActive: weeksOf.get(user).length,
      sessions: fact?.sessions ?? 0,
      analyses: fact?.analyses ?? 0,
      version: fact?.version ?? "",
      device: fact?.device ?? "",
      os: fact?.os ?? "",
      status: last > T - 7 ? "Active this week" : last > T - 28 ? "Active this month" : "Lapsed",
    };
  });
  people.sort((a, b) => (a.lastAt < b.lastAt ? 1 : a.lastAt > b.lastAt ? -1 : 0));

  const tally = (key) => {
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
 */
function featureUsage(rows, { T, W0, shownWeeks, wau }) {
  /** @type {Map<string, { weeks: Map<number, Map<string, number>>, recentPeople: Set<string>, recentUses: number }>} */
  const byName = new Map();
  for (const row of rows) {
    if (LIFECYCLE.includes(row.name)) continue;
    const d = dayNumber(row.day);
    if (d > T) continue;
    if (!byName.has(row.name)) byName.set(row.name, { weeks: new Map(), recentPeople: new Set(), recentUses: 0 });
    const feature = byName.get(row.name);
    const w = weekStart(d);
    if (!feature.weeks.has(w)) feature.weeks.set(w, new Map());
    const week = feature.weeks.get(w);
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
