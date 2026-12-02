(() => {
  "use strict";

  // config.js sets window.VANTAGE_CONFIG.
  const config = /** @type {{ VANTAGE_CONFIG?: { signupUrl?: string } }} */ (window).VANTAGE_CONFIG;
  const signupUrl = config?.signupUrl?.trim();
  if (signupUrl) {
    try {
      const destination = new URL(signupUrl);
      if (!["https:", "http:"].includes(destination.protocol)) {
        throw new Error("The signup form must use an HTTP or HTTPS URL.");
      }
      const links = /** @type {NodeListOf<HTMLAnchorElement>} */ (document.querySelectorAll("[data-signup-link]"));
      links.forEach((link) => {
        link.href = destination.href;
        link.hidden = false;
      });
      const pending = /** @type {HTMLElement} */ (document.querySelector("[data-signup-pending]"));
      pending.hidden = true;
    } catch {
      // Preserve the honest unavailable state if the form URL is missing or invalid.
      console.warn("Vantage: set a valid signupUrl in config.js before publishing.");
    }
  }

  const year = /** @type {HTMLElement} */ (document.getElementById("copyright-year"));
  year.textContent = String(new Date().getFullYear());

  const controls = /** @type {HTMLElement} */ (document.querySelector(".replay-controls"));
  const playButton = /** @type {HTMLButtonElement} */ (document.querySelector(".play-button"));
  const slider = /** @type {HTMLInputElement} */ (document.getElementById("replay-progress"));
  const timeDisplay = /** @type {HTMLElement} */ (document.getElementById("current-time"));
  const path = /** @type {SVGPathElement} */ (document.querySelector("#rally-path"));
  const ball = /** @type {SVGGElement} */ (document.querySelector("#tracked-ball"));
  const duration = 12_000;
  const pathLength = path.getTotalLength();
  let progress = Number(slider.value) / Number(slider.max);
  let playing = false;
  /** @type {number | null} */
  let animationFrame = null;
  /** @type {number | null} */
  let lastTimestamp = null;

  function renderProgress() {
    const point = path.getPointAtLength(progress * pathLength);
    ball.setAttribute("transform", `translate(${point.x} ${point.y})`);
    slider.value = String(Math.round(progress * Number(slider.max)));
    slider.style.setProperty("--progress", `${progress * 100}%`);
    const seconds = Math.floor((progress * duration) / 1_000);
    slider.setAttribute("aria-valuetext", `${seconds} of 12 seconds`);
    timeDisplay.textContent = `00:${String(seconds).padStart(2, "0")}`;
  }

  /** @param {boolean} value */
  function setPlaying(value) {
    playing = value;
    playButton.setAttribute("aria-pressed", String(value));
    playButton.setAttribute("aria-label", value ? "Pause illustrated rally" : "Play illustrated rally");
    lastTimestamp = null;
    if (animationFrame !== null) cancelAnimationFrame(animationFrame);
    animationFrame = null;
    if (value) {
      if (progress >= 1) progress = 0;
      animationFrame = requestAnimationFrame(animate);
    }
  }

  /** @param {DOMHighResTimeStamp} timestamp */
  function animate(timestamp) {
    if (!playing) return;
    if (lastTimestamp !== null) progress = Math.min(1, progress + (timestamp - lastTimestamp) / duration);
    lastTimestamp = timestamp;
    renderProgress();
    if (progress >= 1) setPlaying(false);
    else animationFrame = requestAnimationFrame(animate);
  }

  playButton.addEventListener("click", () => setPlaying(!playing));
  slider.addEventListener("input", () => {
    setPlaying(false);
    progress = Number(slider.value) / Number(slider.max);
    renderProgress();
  });

  const toggles = /** @type {NodeListOf<HTMLButtonElement>} */ (document.querySelectorAll(".overlay-toggle"));
  toggles.forEach((button) => {
    button.addEventListener("click", () => {
      const active = button.getAttribute("aria-pressed") !== "true";
      button.setAttribute("aria-pressed", String(active));
      const layer = /** @type {SVGGElement} */ (document.querySelector(`.${button.dataset.overlay}`));
      layer.style.visibility = active ? "visible" : "hidden";
    });
  });

  // Replay is user initiated; it never auto-plays, including with reduced motion.
  document.addEventListener("visibilitychange", () => {
    if (document.hidden) setPlaying(false);
  });
  if ("IntersectionObserver" in window) {
    new IntersectionObserver(([entry]) => {
      if (!entry.isIntersecting) setPlaying(false);
    }).observe(controls);
  }

  renderProgress();
  controls.hidden = false;
})();
