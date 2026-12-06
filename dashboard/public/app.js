// The dashboard page: loads the numbers for the chosen number of weeks, draws the chosen tab, and
// refreshes every minute while it's open.
import { ago, count, plural } from "./format.js";
import { features, overview, rollout, users } from "./views.js";

/** @import { Data, UI, View } from "./views.js" */

/** @type {Record<string, View>} */
const VIEWS = { overview, features, rollout, users };
/** @type {{ id: string, label: string, title: string, summary: (data: Data) => string }[]} */
const TABS = [
  {
    id: "overview", label: "Overview", title: "The rollout, <em>week by week</em>",
    summary: ({ kpis }) => `${plural(kpis.wau, "person", "people")} used Vantage in the last 7 days, compared with ${count(kpis.wauBefore)} in the previous 7.`,
  },
  {
    id: "features", label: "Features", title: "What people <em>use</em>",
    summary: ({ features }) => `People used ${plural(features.filter((f) => f.people > 0).length, "feature")} in the last 7 days.`,
  },
  {
    id: "rollout", label: "Rollout", title: "From install <em>to analysis</em>",
    summary: ({ kpis }) => `Players have finished a game analysis on ${count(kpis.activated)} of ${plural(kpis.installs, "phone")}.`,
  },
  {
    id: "users", label: "Users", title: "Phones in <em>the rollout</em>",
    summary: ({ kpis }) => `${plural(kpis.installs, "anonymous install")}, most recently active first.`,
  },
];
const WINDOWS = [["8", "8 weeks"], ["12", "12 weeks"], ["26", "26 weeks"]];
/** @type {UI} */
const ui = {
  // Only one of the four tabs: an address such as #constructor or #__proto__ opens the overview.
  tab: TABS.find((tab) => tab.id === location.hash.slice(1))?.id ?? "overview",
  weeks: WINDOWS.find(([w]) => w === localStorage.getItem("weeks"))?.[0] ?? "8",
  active: "weeks",
  retention: "exact",
  used: "4",
  feature: null,
  search: "",
  status: "all",
};
/** @type {Data | null} */
let data = null;
let failed = false;

/** An element the page has. @param {string} selector */
const $ = (selector) => /** @type {HTMLElement} */ (document.querySelector(selector));
/** What the page's choices are kept as, by the name a control gives (data-toggle, data-select). */
const choices = /** @type {Record<string, string | null>} */ (ui);

$("#weeks").innerHTML = WINDOWS.map(
  ([v, label]) => `<button type="button" data-weeks="${v}">${label}</button>`,
).join("");
$("#tabs").innerHTML = TABS.map(
  ({ id, label }) => `<button type="button" role="tab" id="tab-${id}" data-tab="${id}" aria-controls="content">${label}</button>`,
).join("");

function render() {
  const tab = TABS.find((t) => t.id === ui.tab) ?? TABS[0];
  $("#title").innerHTML = tab.title;
  $("#summary").textContent = data?.kpis.installs ? tab.summary(data) : "";
  for (const button of $("#weeks").querySelectorAll("button")) {
    button.setAttribute("aria-pressed", String(button.dataset.weeks === ui.weeks));
  }
  for (const button of $("#tabs").querySelectorAll("button")) {
    const selected = button.dataset.tab === ui.tab;
    button.setAttribute("aria-selected", String(selected));
    button.tabIndex = selected ? 0 : -1;
  }
  $("#updated").textContent = failed
    ? "Couldn't reach the server. Retrying every minute."
    : data
      ? data.lastEventAt ? `Last event ${ago(data.lastEventAt)}` : "No events yet"
      : "";
  const content = $("#content");
  content.setAttribute("aria-labelledby", `tab-${tab.id}`);
  if (!data) {
    content.innerHTML = `<section class="card empty"><p>Loading…</p></section>`;
  } else if (data.kpis.installs === 0) {
    content.innerHTML = `<section class="card empty"><h2>No usage yet</h2><p>Phones send usage here once they run a TestFlight build with the usage reporter. Each phone shows up the first time it opens the app.</p></section>`;
  } else {
    VIEWS[ui.tab](content, data, ui);
  }
}

async function load() {
  try {
    const response = await fetch(`/api/dashboard?weeks=${ui.weeks}`, { cache: "no-store" });
    if (response.status === 401) return location.assign("/login");
    if (!response.ok) throw new Error(String(response.status));
    data = await response.json();
    failed = false;
  } catch {
    failed = true;
  }
  render();
}

document.addEventListener("click", (event) => {
  const clicked = /** @type {Element} */ (event.target);
  const target = /** @type {HTMLElement | null} */ (clicked.closest("button, tr[data-feature]"));
  if (!target) return;
  if (target.dataset.weeks) {
    ui.weeks = target.dataset.weeks;
    localStorage.setItem("weeks", ui.weeks);
    render();
    load();
  } else if (target.dataset.tab) {
    ui.tab = target.dataset.tab;
    history.replaceState(null, "", `#${ui.tab}`);
    render();
  } else if (target.dataset.value && target.parentElement?.dataset.toggle) {
    choices[target.parentElement.dataset.toggle] = target.dataset.value;
    render();
  } else if (target.dataset.feature) {
    ui.feature = target.dataset.feature;
    render();
    window.scrollTo({ top: 0, behavior: "smooth" });
  }
});
$("#tabs").addEventListener("keydown", (event) => {
  const buttons = Array.from($("#tabs").querySelectorAll("button"));
  const index = buttons.findIndex((button) => button === event.target);
  if (index < 0) return;
  const next = {
    ArrowRight: (index + 1) % buttons.length,
    ArrowLeft: (index + buttons.length - 1) % buttons.length,
    Home: 0,
    End: buttons.length - 1,
  };
  if (!Object.hasOwn(next, event.key)) return;
  event.preventDefault();
  const button = buttons[next[/** @type {keyof typeof next} */ (event.key)]];
  button.focus();
  button.click();
});
document.addEventListener("change", (event) => {
  const field = /** @type {HTMLSelectElement} */ (event.target);
  const name = field.dataset?.select;
  if (!name) return;
  choices[name] = field.value;
  render();
});
document.addEventListener("input", (event) => {
  const search = /** @type {HTMLInputElement} */ (event.target);
  if (search.dataset?.input !== "search") return;
  ui.search = search.value;
  const caret = search.selectionStart;
  render();
  const field = /** @type {HTMLInputElement | null} */ (document.querySelector('[data-input="search"]'));
  field?.focus();
  field?.setSelectionRange(caret, caret);
});
document.addEventListener("visibilitychange", () => {
  if (document.visibilityState === "visible") load();
});
setInterval(() => {
  if (document.visibilityState === "visible") load();
}, 60_000);

render();
load();
