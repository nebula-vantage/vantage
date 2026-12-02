// Light or dark, before the first paint: the Appearance choice saved on this browser (Account),
// else the system's, as Blob and Action do. Loaded without defer so the page never flashes the
// other theme. app.js changes the choice through window.vantageTheme.
(() => {
  "use strict";
  const KEY = "vantage-theme";
  const CHOICES = ["system", "light", "dark"];
  const system = window.matchMedia("(prefers-color-scheme: dark)");

  function saved() {
    try {
      const choice = window.localStorage.getItem(KEY);
      return choice !== null && CHOICES.includes(choice) ? choice : "system";
    } catch {
      return "system"; // Storage can be off (private windows, policies).
    }
  }

  /** @param {string} choice */
  function apply(choice) {
    const dark = choice === "dark" || (choice === "system" && system.matches);
    document.documentElement.classList.toggle("dark", dark);
    const meta = /** @type {HTMLMetaElement | null} */ (document.querySelector('meta[name="theme-color"]'));
    if (meta) meta.content = dark ? "#0e1116" : "#f5f6f8";
  }

  // Switch at once: no colour transitions racing each other mid-switch, whether the person picked
  // a theme or the system changed (macOS's Auto appearance does at sunset).
  /** @param {string} choice */
  function switchTo(choice) {
    const root = document.documentElement;
    root.classList.add("theme-switching");
    apply(choice);
    window.requestAnimationFrame(() =>
      window.requestAnimationFrame(() => root.classList.remove("theme-switching")),
    );
  }

  apply(saved());
  system.addEventListener("change", () => switchTo(saved()));

  window.vantageTheme = {
    choices: CHOICES,
    get: saved,
    /** @param {string} choice */
    set(choice) {
      if (!CHOICES.includes(choice)) return;
      try {
        if (choice === "system") window.localStorage.removeItem(KEY);
        else window.localStorage.setItem(KEY, choice);
      } catch {
        // Not saved, but still applied to this page.
      }
      switchTo(choice);
    },
  };
})();
