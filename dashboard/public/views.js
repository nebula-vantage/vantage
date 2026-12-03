// The four tabs. Each fills its element from the dashboard's answer and draws its charts.
import { bars, columns, esc, legend, sparkline } from "./charts.js";
import { ago, count, dayLabel, eventLabel, minutes, pct, phoneName, plural, weekLabel, weekTip, when } from "./format.js";

/** @import { Dashboard } from "../metrics.mjs" */
/** @import { ChartBox } from "./charts.js" */
/** @typedef {Dashboard & { lastEventAt: string | null }} Data  What /api/dashboard answers. */
/**
 * @typedef {{ tab: string, weeks: string, active: string, retention: "exact" | "onOrAfter",
 *   used: string, feature: string | null, search: string, status: string }} UI  What the page shows.
 */
/** @typedef {(el: HTMLElement, data: Data, ui: UI) => void} View  Fills `el` with a tab. */

/** @type {{ key: "new" | "current" | "reactivated" | "resurrected", name: string, color: string }[]} */
const STATES = [
  { key: "new", name: "New", color: "var(--new)" },
  { key: "current", name: "Current", color: "var(--current)" },
  { key: "reactivated", name: "Reactivated", color: "var(--reactivated)" },
  { key: "resurrected", name: "Resurrected", color: "var(--resurrected)" },
];
/** @param {string} name @param {string[][]} options  Each [value, label] @param {string} value */
const toggle = (name, options, value) =>
  `<div class="segmented" data-toggle="${name}">${options
    .map(([v, label]) => `<button type="button" data-value="${v}" aria-pressed="${v === value}">${label}</button>`)
    .join("")}</div>`;
/** @param {string} title @param {string} about @param {string} body @param {string} [control] @param {boolean} [lead] */
const card = (title, about, body, control = "", lead = false) =>
  `<section class="card${lead ? " lead" : ""}"><div class="card-head"><h2>${title}</h2>${control}</div>${about ? `<p class="about">${about}</p>` : ""}${body}</section>`;
/** @param {string} label @param {string} value @param {string} detail */
const tile = (label, value, detail) =>
  `<div class="tile"><div class="value">${value}</div><div class="label">${label}</div><div class="detail">${detail}</div></div>`;
/** @param {number | null} v */
const heat = (v) =>
  v == null
    ? `<td class="num"><div class="heat" style="color:var(--ink-3)">–</div></td>`
    : `<td class="num"><div class="heat" style="background:color-mix(in oklab, var(--new) ${Math.round(5 + v * 30)}%, transparent)">${pct(v)}</div></td>`;

/** A part of the view just written into `el`. @param {HTMLElement} el @param {string} selector */
const part = (el, selector) => /** @type {ChartBox} */ (el.querySelector(selector));

/** @type {View} */
export function overview(el, data, ui) {
  const k = data.kpis;
  const change = k.wau - k.wauBefore;
  el.innerHTML = `
    <div class="tiles">
      ${tile("WAU", count(k.wau), `<span class="${change > 0 ? "up" : change < 0 ? "down" : ""}">${change >= 0 ? "+" : "−"}${count(Math.abs(change))}</span> vs. prior 7 days`)}
      ${tile("MAU", count(k.mau), "last 28 days")}
      ${tile("Installs", count(k.installs), `${count(k.installsThisWeek)} in the last 7 days`)}
      ${tile("Weekly retention", pct(k.weeklyRetention.rate), k.weeklyRetention.of ? `week of ${dayLabel(k.weeklyRetention.week)}, of ${count(k.weeklyRetention.of)} active the week before` : "needs two whole weeks")}
      ${tile("Activation", pct(k.activation), `${count(k.activated)} of ${count(k.installs)} analyzed a game`)}
    </div>
    ${card("Active <em>people</em>", ui.active === "weeks"
      ? "New in their first week, current if active the week before, reactivated after 1–3 weeks away, and resurrected after longer."
      : "People who opened the app each day.", `<div class="chart" id="active"></div>${ui.active === "weeks" ? legend(STATES) : ""}`, toggle("active", [["weeks", "Weeks"], ["days", "Days"]], ui.active), true)}
    <section aria-labelledby="engagement-title">
      <h2 id="engagement-title">Engagement and <em>retention</em></h2>
      <div class="tiles">
        ${tile("Stickiness", pct(k.stickiness), "WAU ÷ MAU")}
        ${tile("W1 retention", pct(k.w1.rate), k.w1.of ? `of ${plural(k.w1.of, "install")} old enough` : "none old enough yet")}
        ${tile("W4 retention", pct(k.w4.rate), k.w4.of ? `of ${plural(k.w4.of, "install")} old enough` : "none old enough yet")}
        ${tile("Quick ratio", k.quickRatio == null ? "–" : k.quickRatio.toFixed(1), k.quickRatioWeek ? (k.quickRatio == null ? `no one churned, week of ${dayLabel(k.quickRatioWeek)}` : `gained ÷ churned, week of ${dayLabel(k.quickRatioWeek)}`) : "needs a whole week")}
        ${tile("Sessions", k.sessionsPerPerson == null ? "–" : k.sessionsPerPerson.toFixed(1), `per active person in 7 days, median ${minutes(k.medianSession)}`)}
      </div>
    </section>
    <div class="grid">
      ${card("Retention by install week", ui.retention === "exact" ? "Back in week N after the week they installed." : "Back in week N or any week after.", `<div class="chart" id="retention"></div><p class="note" id="retention-note"></p>`, toggle("retention", [["exact", "Week N"], ["onOrAfter", "N or later"]], ui.retention))}
      ${card(`Weeks active in the last ${ui.used === "4" ? 4 : 8}`, "People who used it in at least one of the last 7-day stretches, by how many they did.", `<div class="chart" id="used"></div>`, toggle("used", [["4", "Last 4"], ["8", "Last 8"]], ui.used))}
    </div>
    ${card("Install weeks", "Each install week's people, and the share back in weeks 1, 2, 4 and 8 after it.", `<div class="table-wrap"><table><thead><tr><th>Installed</th><th class="num">People</th><th class="num">W1</th><th class="num">W2</th><th class="num">W4</th><th class="num">W8</th></tr></thead><tbody>${data.cohorts
      .map((c) => `<tr><td>${c.partial ? "This week" : `Week of ${dayLabel(c.week)}`}</td><td class="num">${c.people}</td>${heat(c.w1)}${heat(c.w2)}${heat(c.w4)}${heat(c.w8)}</tr>`)
      .join("")}</tbody></table></div>`)}
    ${card("Growth accounting, weekly", "New, retained and resurrected people each week, and those who churned below the line.", `<div class="chart" id="growth"></div>${legend([STATES[0], { name: "Retained", color: "var(--current)" }, { name: "Resurrected", color: "var(--resurrected)" }, { name: "Churned", color: "var(--churned)" }])}`)}
  `;
  if (ui.active === "weeks") {
    columns(part(el, "#active"), {
      labels: data.weekly.map(weekLabel), tips: data.weekly.map(weekTip), stacked: true,
      series: STATES.map((s) => ({ ...s, values: data.weekly.map((w) => w[s.key]) })),
    });
  } else {
    columns(part(el, "#active"), {
      labels: data.daily.map((d) => dayLabel(d.day)),
      series: [{ name: "People", color: "var(--new)", values: data.daily.map((d) => d.people) }],
    });
  }
  const mode = ui.retention;
  columns(part(el, "#retention"), {
    labels: data.retention.map((r) => `W${r.n}`),
    tips: data.retention.map((r) => `Week ${r.n}, of ${plural(r.of, "install")} old enough`),
    series: [{ name: "Back", color: "var(--new)", values: data.retention.map((r) => r[mode]) }],
    yFormat: pct, yMax: 1, valueLabels: pct,
  });
  const notes = [
    ...data.retention.filter((r) => r.of > 0 && r[mode] === 0).map((r) => `W${r.n}: none of ${r.of} back.`),
    ...data.retention.filter((r) => r.of === 0).map((r) => `W${r.n}: no installs old enough yet.`),
  ];
  part(el, "#retention-note").textContent = notes.join(" ");
  const used = ui.used === "4" ? data.weeksUsed4 : data.weeksUsed8;
  columns(part(el, "#used"), {
    labels: used.map((u) => String(u.weeks)), tips: used.map((u) => plural(u.weeks, "week")),
    series: [{ name: "People", color: "var(--new)", values: used.map((u) => u.people) }],
  });
  columns(part(el, "#growth"), {
    labels: data.growth.map(weekLabel), tips: data.growth.map(weekTip), stacked: true,
    series: [
      { name: "New", color: "var(--new)", values: data.growth.map((w) => w.new) },
      { name: "Retained", color: "var(--current)", values: data.growth.map((w) => w.retained) },
      { name: "Resurrected", color: "var(--resurrected)", values: data.growth.map((w) => w.resurrected) },
      { name: "Churned", color: "var(--churned)", values: data.growth.map((w) => w.churned) },
    ],
  });
}

/** @type {View} */
export function features(el, data, ui) {
  const list = data.features;
  if (!list.length) {
    el.innerHTML = `<section class="card empty"><h2>No features used yet</h2><p>Each feature shows here once a phone reports using it.</p></section>`;
    return;
  }
  const chosen = list.find((f) => f.name === ui.feature) ?? list[0];
  el.innerHTML = `
    ${card("Feature use by <em>week</em>", "Bars show how many people used the feature each week. The line counts every use.", `<div class="chart" id="feature"></div>${legend([{ name: "People", color: "var(--new)" }, { name: "Uses", color: "var(--current)" }])}`,
      `<select class="inline" data-select="feature" aria-label="Feature">${list.map((f) => `<option value="${esc(f.name)}" ${f === chosen ? "selected" : ""}>${esc(eventLabel(f.name))}</option>`).join("")}</select>`, true)}
    ${card("Features", `${plural(data.kpis.wau, "person was", "people were")} active in the last 7 days. “Used again” is the share who used a feature one week and returned to it the next, across the last 4 full weeks.`, `<div class="table-wrap"><table><thead><tr><th>Feature</th><th class="num">Share of WAU</th><th class="num hide-phone">People</th><th class="num hide-phone">Uses</th><th class="num">Used again</th><th class="hide-phone">Weekly</th></tr></thead><tbody>${list
      .map((f) => `<tr class="pick ${f === chosen ? "on" : ""}" data-feature="${esc(f.name)}"><td><button type="button" class="row-title" data-feature="${esc(f.name)}" aria-pressed="${f === chosen}">${esc(eventLabel(f.name))}</button><span class="sub">${esc(f.name)}</span></td><td class="num">${pct(f.shareOfWau)}</td><td class="num hide-phone">${f.people}</td><td class="num hide-phone">${f.uses}</td><td class="num">${pct(f.again.rate)}${f.again.of ? `<span class="sub">of ${f.again.of}</span>` : ""}</td><td class="hide-phone">${sparkline(f.weekly.map((w) => w.people))}</td></tr>`)
      .join("")}</tbody></table></div>`)}
  `;
  columns(part(el, "#feature"), {
    labels: chosen.weekly.map(weekLabel), tips: chosen.weekly.map(weekTip),
    series: [{ name: "People", color: "var(--new)", values: chosen.weekly.map((w) => w.people) }],
    line: { name: "Uses", color: "var(--current)", values: chosen.weekly.map((w) => w.uses) },
  });
}

/** @type {View} */
export function rollout(el, data) {
  const f = data.funnel;
  /** @param {number} n @param {number} of */
  const step = (n, of) => (of ? `${pct(n / of)}<span class="sub">${n}</span>` : "–");
  el.innerHTML = `
    ${card("Installs by <em>week</em>", `${plural(data.kpis.installs, "phone")} opened the app. ${count(data.kpis.installsThisWeek)} first opened it in the last 7 days.`, `<div class="chart" id="installs"></div>${legend([{ name: "New that week", color: "var(--new)" }, { name: "All installs", color: "var(--current)" }])}`, "", true)}
    <div class="grid">
      ${card("How far people get", "Each step as a share of every phone that opened the app.", bars([
        { name: "Opened the app", people: f.installs }, { name: "Has an account", people: f.account },
        { name: "Added a game", people: f.added }, { name: "Analyzed a game", people: f.analyzed },
        { name: "Came back another week", people: f.returned }], f.installs || 1))}
      ${card("Builds", "The build each phone last opened.", bars(data.builds.map((b) => ({ ...b, name: b.name === "Unknown" ? b.name : `Vantage ${b.name}` }))))}
    </div>
    ${card("By install week", "How far each install week's people got.", `<div class="table-wrap"><table><thead><tr><th>Installed</th><th class="num">Phones</th><th class="num">Account</th><th class="num">Added a game</th><th class="num">Analyzed</th><th class="num">Came back</th></tr></thead><tbody>${data.funnelByWeek
      .map((w) => `<tr><td>${w.partial ? "This week" : `Week of ${dayLabel(w.week)}`}</td><td class="num">${w.installs}</td><td class="num">${step(w.account, w.installs)}</td><td class="num">${step(w.added, w.installs)}</td><td class="num">${step(w.analyzed, w.installs)}</td><td class="num">${step(w.returned, w.installs)}</td></tr>`)
      .join("")}</tbody></table></div>`)}
    <div class="grid">
      ${card("Phones", "", bars(data.devices))}
      ${card("iOS", "", bars(data.systems))}
    </div>
  `;
  columns(part(el, "#installs"), {
    labels: data.installsByWeek.map(weekLabel), tips: data.installsByWeek.map(weekTip),
    series: [{ name: "New that week", color: "var(--new)", values: data.installsByWeek.map((w) => w.new) }],
    line: { name: "All installs", color: "var(--current)", values: data.installsByWeek.map((w) => w.total) },
  });
}

/** @type {View} */
export function users(el, data, ui) {
  const words = ui.search.trim().toLowerCase();
  const shown = data.users.filter(
    (u) => (ui.status === "all" || u.status === ui.status) &&
      (!words || [phoneName(u.user), u.device, u.version, u.os].some((v) => v.toLowerCase().includes(words))),
  );
  el.innerHTML = `
    <div class="toolbar">
      <input type="search" data-input="search" placeholder="Search phones, builds, iOS" value="${esc(ui.search)}" aria-label="Search phones">
      <select data-select="status" aria-label="Last active">${[["all", "Everyone"], ["Active this week", "Active this week"], ["Active this month", "Active this month"], ["Lapsed", "Lapsed"]]
        .map(([v, l]) => `<option value="${v}" ${v === ui.status ? "selected" : ""}>${l}</option>`).join("")}</select>
    </div>
    <section class="card">${shown.length ? `<div class="table-wrap"><table><thead><tr><th>Phone</th><th>Last active</th><th class="num">Weeks active</th><th class="num hide-phone">Sessions</th><th class="num hide-phone">Analyses</th></tr></thead><tbody>${shown
      .map((u) => `<tr><td title="Install ID: ${esc(u.user)}"><span class="row-title">${esc(phoneName(u.user))}</span><span class="sub">${esc([u.device, u.version && `Vantage ${u.version}`, u.os, `first opened ${when(u.firstAt)}`].filter(Boolean).join(", "))}</span></td><td>${ago(u.lastAt)}<span class="sub status-text${u.status === "Active this week" ? " active" : ""}">${u.status}</span></td><td class="num">${u.weeksActive}</td><td class="num hide-phone">${u.sessions}</td><td class="num hide-phone">${u.analyses}</td></tr>`)
      .join("")}</tbody></table></div>` : `<div class="empty"><h2>No phones match</h2><p>Try another search or Everyone.</p></div>`}</section>
  `;
}
