// The dashboard page: loads the numbers for the chosen number of weeks, draws the chosen tab, and
// refreshes every minute while it's open.
import { ago } from "./format.js";
import { features, overview, rollout, users } from "./views.js";

const VIEWS = { overview, features, rollout, users };
const TABS = [["overview", "Overview"], ["features", "Features"], ["rollout", "Rollout"], ["users", "Users"]];
const WINDOWS = [["8", "8 weeks"], ["12", "12 weeks"], ["26", "26 weeks"]];
const ui = {
  tab: VIEWS[location.hash.slice(1)] ? location.hash.slice(1) : "overview",
  weeks: WINDOWS.some(([w]) => w === localStorage.getItem("weeks")) ? localStorage.getItem("weeks") : "8",
  active: "weeks",
  retention: "exact",
  used: "4",
  feature: null,
  search: "",
  status: "all",
};
let data = null;
let failed = false;

const $ = (selector) => document.querySelector(selector);

function render() {
  $("#weeks").innerHTML = WINDOWS.map(
    ([v, label]) => `<button type="button" data-weeks="${v}" aria-pressed="${v === ui.weeks}">${label}</button>`,
  ).join("");
  $("#tabs").innerHTML = TABS.map(
    ([v, label]) => `<button type="button" role="tab" data-tab="${v}" aria-selected="${v === ui.tab}">${label}</button>`,
  ).join("");
  $("#updated").textContent = failed
    ? "Couldn't reach the server. Retrying every minute."
    : data
      ? data.lastEventAt ? `Last event ${ago(data.lastEventAt)}` : "No events yet"
      : "";
  const content = $("#content");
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
  const target = event.target.closest("button, tr[data-feature]");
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
    ui[target.parentElement.dataset.toggle] = target.dataset.value;
    render();
  } else if (target.dataset.feature) {
    ui.feature = target.dataset.feature;
    render();
    window.scrollTo({ top: 0, behavior: "smooth" });
  }
});
document.addEventListener("change", (event) => {
  const name = event.target.dataset?.select;
  if (!name) return;
  ui[name] = event.target.value;
  render();
});
document.addEventListener("input", (event) => {
  if (event.target.dataset?.input !== "search") return;
  ui.search = event.target.value;
  const caret = event.target.selectionStart;
  render();
  const field = $('[data-input="search"]');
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
