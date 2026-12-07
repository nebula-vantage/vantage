"use strict";

// The browser owns presentation, local video playback, and practice checkmarks.
// Reports and answers come from the same versioned API a future mobile client can use.
/**
 * The server's documents (vantage/coaching_server.py and the modules it calls), by the fields
 * this file reads.
 * @typedef {Error & { status?: number, code?: string, field?: string }} ApiError what api.js's
 *   request() throws: the HTTP status, and the form field an account error is about
 * @typedef {{ id: string, name: string, email: string, initials: string }} Account
 *   accounts.py's AccountStore.public
 * @typedef {object} AccountStatus GET /api/account (AccountStore.status), as this page last
 *   knew it: signing in and editing the profile update it here
 * @property {boolean} [has_account]
 * @property {Account | null} [account] the signed-in account, else null
 * @property {string | null} [email] the account's, for Sign in
 * @property {string | null} [first_name]
 * @typedef {{ frame_index: number, time_s: number, court: number[], call: string, quality_flags?: string[] }}
 *   Bounce a bounce candidate: where on the court (metres), and whether it was projected IN or OUT
 * @typedef {object} Stats a game's measurements (coaching.py's validate_stats)
 * @property {{ duration_s: number }} video
 * @property {{ status: string, ball_detection_coverage: number, warnings: string[] }} quality
 *   status: "heuristic", "limited_evidence" or "insufficient_evidence"
 * @property {number} rally_count
 * @property {number} shot_count
 * @property {number | null} [avg_ball_speed_kmh]
 * @property {Bounce[]} [in_out_calls]
 * @typedef {object} Session an open game: GET /api/sessions/<id> (SessionLibrary.session),
 *   GET /api/demo, or POST /api/session for an imported stats.json
 * @property {string} id
 * @property {string} name
 * @property {boolean} is_demo
 * @property {Stats} stats
 * @property {string | null} video_url
 * @property {string | null} [overlay_url] the live overlay (overlay.js) for the game's own video
 * @property {boolean} [is_temporary] set here on an import, which only this page keeps
 * @typedef {object} LibraryGame a card in Games: GET /api/sessions (SessionLibrary.list_sessions),
 *   or an import that libraryEntries lists the same way
 * @property {string} id
 * @property {string} name
 * @property {boolean} is_demo
 * @property {number} duration_s
 * @property {string} [analyzed_at] when the analysis was saved (ISO 8601); imports have none
 * @property {{ status: string, coverage: number }} quality
 * @property {number | null} [rally_count] null when too little of the ball was seen to count
 * @property {number | null} [shot_count]
 * @property {boolean} has_video
 * @property {boolean} [has_coach_review]
 * @property {string | null} [coach_next_focus]
 * @property {string | null} [thumbnail_url]
 * @property {boolean} [is_temporary]
 * @typedef {{ status: string, coverage: number, label: string, warnings: string[] }} GameQuality
 * @typedef {{ label: string, value: string | number | null, unit?: string, detail?: string }} Metric
 * @typedef {{ id: string, title: string, body: string, evidence: { label: string, value: string | number }[],
 *   moment_id?: string }} Insight
 * @typedef {{ id: string, title: string, reason: string, start_s: number, end_s: number }} Moment
 * @typedef {{ id: string, title: string, minutes: number, why: string, steps: string[], target: string }} Drill
 * @typedef {object} CoachingReport POST /api/report (coaching.py's build_report) for a game and focus
 * @property {string} headline
 * @property {string} summary
 * @property {GameQuality} quality
 * @property {Metric[]} metrics
 * @property {Insight[]} insights
 * @property {Moment[]} moments
 * @property {Drill[]} drills
 * @property {string[]} suggested_questions
 * @typedef {{ start_s: number, end_s: number, title: string }} ReviewMoment a stretch of the video
 *   to play: a report's moment, a bounce, or a moment the coach picked
 * @typedef {{ kind: "games" } | { kind: "account" } | { kind: "sign-in" } | { kind: "create-account" }
 *   | { kind: "missing" } | { kind: "game", id: string, tab: string }} Route the page the address
 *   names (readRoute); a game's id is "demo" for the sample
 * @typedef {{ role: string, content: string }} ChatTurn a turn of the conversation, as the server is sent it
 * @typedef {object} ChatResult how an answer was made: POST /api/chat's (coaching.py's
 *   local_answer, coaching_ai.py's answer_question), or coachChatResult's from the AI coach; a
 *   question about the paused video keeps its time too
 * @property {string} [source] "local", "openai" (the OpenAI API), "codex" (the ChatGPT plan through
 *   Codex) or "ai-coach"
 * @property {string} [warning]
 * @property {string} [model] the model a generated text answer names, when the server pinned one
 * @property {string[]} [evidence_ids] the report's insights and moments the answer rests on
 * @property {string} [engine_label]
 * @property {number} [at_s] the video time a question asked about
 * @property {CoachMoment[]} [frames]
 * @property {CoachMoment[]} [chips]
 * @property {string[]} [follow_ups]
 * @typedef {{ role: string, text: string, result?: ChatResult }} ChatEntry a message in the chat
 * @typedef {object} GameSnapshot a game opened before, as it was left (rememberCurrentGame)
 * @property {Session} session
 * @property {CoachingReport | null} report
 * @property {string} focus
 * @property {ChatTurn[]} history
 * @property {ChatEntry[]} chatEntries
 * @property {File | null} videoFile
 * @property {number} videoTime
 * @property {CoachStatus | null} coachStatus
 * @property {number} coachReceivedAt
 * @typedef {{ state: string, [field: string]: unknown }} CoachStatus GET /api/coach/<id>
 *   (video_coach.py's CoachService.status): its state ("none", "queued", "preparing", "coaching",
 *   "completed", "failed" or "cancelled"), then available, reason, stage, elapsed_s, error, the
 *   review (analysis, meta) and its moments, untrusted and each checked where it's read
 * @typedef {{ id: string, label: string, detail?: string | null }} CoachEngine a coach in
 *   /api/config's coach.engines (coach_engines.py's configuration)
 * @typedef {object} CoachMoment a time to play from the coach: a moment it studied, a frame or a
 *   time it mentioned
 * @property {string} [id]
 * @property {number} time_s
 * @property {number | null} [start_s]
 * @property {number | null} [end_s]
 * @property {string} [kind] for a moment: "rally_start", "shot", "bounce", …
 * @property {string} [title]
 * @property {string} [frame_url] a still of the moment
 * @typedef {{ analysis: Record<string, unknown>, meta: Record<string, unknown> | null, moments: CoachMoment[] }}
 *   CoachReview a saved review, for the export (coachReview)
 * @typedef {object} AnalysisJobInfo a video upload being analyzed: GET /api/analysis/<id>
 *   (coaching_jobs.py's job.public)
 * @property {string} id
 * @property {string} name
 * @property {string} stage
 * @property {number | null} progress
 * @property {number} frames_done
 * @property {number} total_frames
 * @property {string | null} [error]
 * @property {boolean} [cancellable] false once the game is saved
 * @property {string} [session_id] the saved game, once completed
 * @typedef {AnalysisJobInfo & ({ status: "awaiting_calibration", video: AnalysisVideo }
 *   | { status: "preparing" | "queued" | "analyzing" | "rendering" | "completed" | "failed" | "cancelled", video?: AnalysisVideo })} AnalysisJob
 *   with the prepared video once it waits for the court's corners
 * @typedef {{ width: number, height: number, fps: number, duration_s: number }} AnalysisVideo
 * @typedef {Event & { target: HTMLInputElement & { files: FileList } }} FileChoiceEvent a file
 *   input's change event
 */
/** Looks up an element of index.html; each caller knows its kind. @param {string} id @returns {any} */
const $ = (id) => document.getElementById(id);
/**
 * What the page holds: the open game, its report and chat, and the library.
 * @typedef {object} State
 * @property {Session | null} session
 * @property {CoachingReport | null} report
 * @property {string} focus
 * @property {LibraryGame[]} sessions
 * @property {Map<string, Session>} temporarySessions imports, by id
 * @property {Map<string, GameSnapshot>} gameSnapshots by game id
 * @property {ChatEntry[]} chatEntries
 * @property {File | null} videoFile a video chosen on this computer for the open game
 * @property {{ id: string, time: number } | null} pendingResume
 * @property {Route | null} route
 * @property {string} routeError
 * @property {boolean} libraryError
 * @property {boolean} libraryLoaded
 * @property {boolean} booting
 * @property {number} reportGeneration
 * @property {boolean} reportLoading
 * @property {string} reportError
 * @property {boolean} aiAvailable
 * @property {string} aiProvider the text chat's provider: "openai-api" or "codex"
 * @property {number} generation
 * @property {number} chatGeneration
 * @property {ChatTurn[]} history
 * @property {boolean} chatBusy
 * @property {string | null} videoURL videoFile's object URL
 * @property {boolean} hasVideo
 * @property {boolean} videoFailed
 * @property {ReviewMoment | null} pendingSeek
 * @property {number | null} replayStartAt
 * @property {{ id: string, busy?: boolean } | null} renaming
 * @property {boolean} deleting
 * @property {string} bounceFilter
 * @property {number | null} selectedBounceFrame
 * @property {Set<string>} completed the drills checked off in the open plan
 */
/** @type {State} */
const state = {
  session: null,
  report: null,
  focus: "consistency",
  sessions: [],
  temporarySessions: new Map(),
  gameSnapshots: new Map(),
  chatEntries: [],
  videoFile: null,
  pendingResume: null,
  route: null,
  routeError: "",
  libraryError: false,
  libraryLoaded: false,
  booting: true,
  reportGeneration: 0,
  reportLoading: false,
  reportError: "",
  aiAvailable: false,
  aiProvider: "openai-api",
  generation: 0,
  chatGeneration: 0,
  history: [],
  chatBusy: false,
  videoURL: null,
  hasVideo: false,
  // The game’s own saved recording wouldn’t play (syncVideoButton).
  videoFailed: false,
  pendingSeek: null,
  // Where the 3D replay starts when Review opens it for a game without video (replayMoment).
  replayStartAt: null,
  // The game being renamed in its header ({ id, busy }), else null.
  renaming: null,
  deleting: false,
  bounceFilter: "all",
  selectedBounceFrame: null,
  completed: new Set(),
};
// The AI video coach belongs to saved games only. Its status is server-owned; the
// browser keeps one game's copy, guarded by `generation` and request `seq` numbers.
const COACH_ENGINE_KEY = "vantage.coach.engine";
/** A running review's states; also asked about a game with no status yet. @type {Set<string | undefined>} */
const COACH_RUNNING = new Set(["queued", "preparing", "coaching"]);
const COACH_POLL_MS = 2000;
const COACH_LEAD_IN_S = 1;
const COACH_SUGGESTIONS = [
  "What’s the #1 thing I should work on?",
  "How was our positioning at the kitchen line?",
  "Which moment should I rewatch first?",
];
/** @type {Record<string, string>} */
const COACH_STAGES = {
  queued: "Waiting for your coach to start…",
  preparing: "Picking key moments from your video",
  coaching: "Your coach is watching the key moments",
};
/** @type {Record<string, string>} */
const MOMENT_KINDS = {
  rally_start: "Rally start", shot: "Shot", bounce: "Bounce",
  rally_end: "Rally end", positioning: "Positioning", overview: "Overview",
};
/** Highest first. Whatever the coach sent can be looked up in it. @type {readonly unknown[]} */
const PRIORITIES = ["high", "medium", "low"];
/**
 * @typedef {object} CoachState the open game's AI coach
 * @property {boolean} configured
 * @property {CoachEngine[]} engines the coaches this computer can use
 * @property {string | null} defaultEngine
 * @property {CoachStatus | null} status
 * @property {string | null} statusFor the game `status` is about
 * @property {number} receivedAt
 * @property {string} error
 * @property {string} pollError
 * @property {boolean} actionBusy
 * @property {string} actionError
 * @property {boolean} cancelling
 * @property {boolean} editing
 * @property {number} generation
 * @property {number} seq
 * @property {number} appliedSeq
 * @property {number | null} pollTimer
 * @property {number | null} tickTimer
 * @property {string | null} formFor the game the start form was filled in for
 * @property {string} reviewKey
 * @property {string} chatMode
 */
/** @type {CoachState} */
const coach = {
  configured: false,
  engines: [],
  defaultEngine: null,
  status: null,
  statusFor: null,
  receivedAt: 0,
  error: "",
  pollError: "",
  actionBusy: false,
  actionError: "",
  cancelling: false,
  editing: false,
  generation: 0,
  seq: 0,
  appliedSeq: 0,
  pollTimer: null,
  tickTimer: null,
  formFor: null,
  reviewKey: "",
  chatMode: "",
};
/** @type {number | undefined} */
let toastTimer;

/**
 * @template {keyof HTMLElementTagNameMap} K
 * @param {K} tag @param {string} [className] @param {unknown} [text] shown as text, whatever it is
 * @returns {HTMLElementTagNameMap[K]}
 */
function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined && text !== null) node.textContent = String(text);
  return node;
}

/** @param {string} id @param {(Node | string)[]} nodes */
function replace(id, nodes) {
  $(id).replaceChildren(...nodes);
}
/** @param {unknown} value @returns {number} */
function number(value) {
  return typeof value === "number" && Number.isFinite(value) ? value : 0;
}
/** @param {unknown} value */
function percent(value) {
  return `${Math.round(Math.max(0, Math.min(1, number(value))) * 100)}%`;
}
/** @param {unknown} value seconds */
function time(value) {
  const seconds = Math.max(0, Math.floor(number(value)));
  return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;
}
// A short note at the bottom of the screen. It goes after 4.5 s, or at once with its ×: on a phone
// it covered the stat tiles and half of Analyze my game until then.
/** @param {string} message */
function notice(message) {
  $("toast-message").textContent = message;
  $("toast").hidden = false;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(hideNotice, 4500);
}
function hideNotice() {
  clearTimeout(toastTimer);
  $("toast").hidden = true;
}
/** @param {string} message */
function showError(message) {
  $("error-banner").textContent = message;
  $("error-banner").hidden = !message;
}

$("toast-close").addEventListener("click", hideNotice);

const api = globalThis.VantageAPI.request;

// Accounts. The server owns the account and its session cookie; the browser keeps only what
// the screens show. Every string here matches the iPhone app (docs/app-experience.md).
/**
 * @type {{ status: AccountStatus | null, busy: boolean, nextPath: string, leaving: boolean, started: boolean,
 *   unavailable: boolean }}
 */
const account = {
  status: null, busy: false, nextPath: "/games", leaving: false, started: false, unavailable: false,
};
/**
 * Each rule's message for a value, or "" when the value is fine.
 * @type {Record<"name" | "email" | "password", (value: string) => string>}
 */
const ACCOUNT_RULES = {
  name: (value) => {
    const name = value.trim().replace(/\s+/g, " ");
    return name && name.length <= 80 ? "" : "Enter your name.";
  },
  email: (value) => {
    const email = value.trim().toLowerCase();
    return email.length <= 254 && /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)
      ? "" : "Enter a valid email address.";
  },
  password: (value) => value.length >= 8 && value.length <= 128 ? "" : "Use at least 8 characters.",
};

function signedInAccount() {
  return account.status?.account || null;
}
/** @returns {"sign-in" | "create-account"} */
function authKind() {
  return account.status?.has_account ? "sign-in" : "create-account";
}
// Only Vantage's own pages are valid places to return to after signing in.
/** @param {string | null} path */
function safeNext(path) {
  const clean = typeof path === "string" ? path.replace(/(.)\/$/, "$1") : "";
  if (/^\/(?:games(?:\/[a-z0-9]+(?:\/(?:coaching|replay))?)?|account)$/.test(clean)) return clean;
  // A game link with a section that doesn't exist (an old or mistyped one) opens the game.
  const game = /^\/games\/([a-z0-9]+)\//.exec(clean);
  return game ? `/games/${game[1]}` : "/games";
}

/** @param {string} prefix @param {string} field @param {string} message */
function fieldError(prefix, field, message) {
  const input = $(`${prefix}-${field.replace("_", "-")}`);
  const error = $(`${prefix}-${field.replace("_", "-")}-error`);
  if (!input || !error) return false;
  error.textContent = message;
  error.hidden = !message;
  if (message) input.setAttribute("aria-invalid", "true");
  else input.removeAttribute("aria-invalid");
  return true;
}
/** @param {HTMLElement} form */
function clearFieldErrors(form) {
  form.querySelectorAll(".field-error").forEach((node) => { node.hidden = true; node.textContent = ""; });
  form.querySelectorAll("[aria-invalid]").forEach((node) => node.removeAttribute("aria-invalid"));
}
// Check fields with the shared rules; show each message and focus the first invalid field.
/** @param {string} prefix @param {[string, keyof typeof ACCOUNT_RULES][]} rules field, rule */
function validateFields(prefix, rules) {
  let first = null;
  for (const [field, rule] of rules) {
    const message = ACCOUNT_RULES[rule]($(`${prefix}-${field}`).value);
    fieldError(prefix, field, message);
    if (message && !first) first = field;
  }
  if (first) $(`${prefix}-${first}`).focus();
  return !first;
}

function renderAuth() {
  const creating = authKind() === "create-account";
  const status = account.status;
  $("auth-eyebrow").textContent = account.unavailable ? "VANTAGE" : creating ? "GET STARTED" : "WELCOME BACK";
  $("auth-title").textContent = account.unavailable ? "Vantage can't open your account"
    : creating ? "Create your account" : "Sign in to Vantage";
  $("auth-copy").hidden = account.unavailable;
  $("auth-copy").textContent = creating
    ? "Your games, replays and coaching, in one place."
    : status?.first_name ? `Pick up where you left off, ${status.first_name}.` : "Pick up where you left off.";
  $("auth-name-field").hidden = !creating;
  $("auth-forgot").hidden = creating;
  if (creating) $("auth-forgot-help").hidden = true;
  $("auth-password").autocomplete = creating ? "new-password" : "current-password";
  $("auth-password").placeholder = creating ? "At least 8 characters" : "";
  $("auth-submit").textContent = account.busy
    ? creating ? "Creating account…" : "Signing in…"
    : creating ? "Create account" : "Sign in";
  $("auth-submit").disabled = account.busy;
  document.title = `${creating ? "Create account" : "Sign in"} · Vantage`;
}

/** @param {string} [error] @param {{ unavailable?: boolean }} [options] */
function showAuth(error = "", { unavailable = false } = {}) {
  const kind = authKind();
  const params = new URLSearchParams(window.location.search);
  const current = readRoute();
  account.nextPath = safeNext(current.kind === "sign-in" || current.kind === "create-account"
    ? params.get("next") : window.location.pathname);
  const query = account.nextPath === "/games" ? "" : `?next=${encodeURIComponent(account.nextPath)}`;
  window.history.replaceState({}, "", `/${kind}${query}`);
  state.route = { kind };
  document.body.classList.remove("is-booting");
  document.body.classList.add("is-auth");
  $("auth-page").hidden = false;
  if (kind === "sign-in" && !$("auth-email").value && account.status?.email) {
    $("auth-email").value = account.status.email;
  }
  $("auth-error").textContent = error;
  $("auth-error").hidden = !error;
  // When Vantage can't say whether an account exists, offer a retry instead of a form.
  account.unavailable = unavailable;
  $("auth-retry").hidden = !unavailable;
  $("auth-form").classList.toggle("is-unavailable", unavailable);
  renderAuth();
  if (unavailable) {
    $("auth-retry").focus({ preventScroll: true });
    return;
  }
  const focus = kind === "create-account" ? "auth-name" : $("auth-email").value ? "auth-password" : "auth-email";
  $(focus).focus({ preventScroll: true });
}

/** @param {SubmitEvent} event */
async function submitAuth(event) {
  event.preventDefault();
  if (account.busy) return;
  const creating = authKind() === "create-account";
  clearFieldErrors($("auth-form"));
  $("auth-error").hidden = true;
  if (!validateFields("auth", creating
    ? [["name", "name"], ["email", "email"], ["password", "password"]]
    : [["email", "email"]])) return;
  // An empty password is never sent, so it can't count as a wrong attempt. The button stays
  // enabled because browsers hide autofilled passwords from scripts until you interact.
  if (!creating && !$("auth-password").value) {
    $("auth-password").focus();
    return;
  }
  /** @type {{ email: string, password: string, name?: string }} */
  const body = { email: $("auth-email").value, password: $("auth-password").value };
  if (creating) body.name = $("auth-name").value;
  account.busy = true;
  renderAuth();
  try {
    const result = await api(creating ? "/api/account/create" : "/api/account/sign-in", body);
    account.status = { has_account: true, account: result.account, email: result.account.email,
      first_name: result.account.name.split(" ")[0] };
    $("auth-password").value = "";
    account.busy = false;
    await enterApp();
  } catch (caught) {
    const error = /** @type {ApiError} */ (caught);
    account.busy = false;
    if (error.status === 409) {
      // The account was created in another tab, which may have signed this browser in too.
      try {
        account.status = await api("/api/account");
      } catch {
        account.status = { ...account.status, has_account: true };
      }
      if (signedInAccount()) {
        await enterApp();
        return;
      }
      $("auth-email").value = "";
      showAuth(error.message);
      return;
    }
    if (!error.field || !fieldError("auth", error.field, error.message)) {
      $("auth-error").textContent = error.message || "Couldn't reach Vantage. Check that it's running.";
      $("auth-error").hidden = false;
    }
    ($(`auth-${error.field}`) || $("auth-password")).focus();
    renderAuth();
  }
}

async function enterApp() {
  window.history.replaceState({}, "", account.nextPath);
  document.body.classList.remove("is-auth", "is-booting");
  $("auth-page").hidden = true;
  renderAccount();
  await startApp();
}

// Sign-out, an expired session and a reset account all start over from a fresh page, so no
// game, video or conversation from the previous session stays in memory.
/** @param {string} [next] the page to come back to */
function leaveForSignIn(next = window.location.pathname) {
  if (account.leaving) return;
  account.leaving = true;
  const target = safeNext(next);
  window.location.replace(target === "/games" ? "/sign-in" : `/sign-in?next=${encodeURIComponent(target)}`);
}
globalThis.VantageAPI.onSignedOut(() => leaveForSignIn());

function renderAccount() {
  const me = signedInAccount();
  if (!me) return;
  $("account-initials").textContent = me.initials;
  $("account-name").textContent = me.name;
  $("account-page-initials").textContent = me.initials;
  $("account-page-name").textContent = me.name;
  $("account-page-email").textContent = me.email;
  $("password-username").value = me.email;
  if (!$("profile-form").contains(document.activeElement)) {
    $("profile-name").value = me.name;
    $("profile-email").value = me.email;
  }
  renderAccountButtons();
}

// Save changes waits for an edit and Change password for both fields, as on iPhone.
function renderAccountButtons() {
  const me = signedInAccount();
  const name = $("profile-name").value.trim().replace(/\s+/g, " ");
  const email = $("profile-email").value.trim().toLowerCase();
  $("profile-save").disabled = !me || (name === me.name && email === me.email);
  $("password-save").disabled = !$("current-password").value || !$("new-password").value;
}

/** @param {SubmitEvent} event */
async function saveProfile(event) {
  event.preventDefault();
  const form = $("profile-form");
  clearFieldErrors(form);
  $("profile-status").textContent = "";
  if (!validateFields("profile", [["name", "name"], ["email", "email"]])) return;
  $("profile-save").disabled = true;
  try {
    const result = await api("/api/account/profile", { name: $("profile-name").value, email: $("profile-email").value });
    account.status = { ...account.status, account: result.account, email: result.account.email };
    /** @type {HTMLElement | null} */ (document.activeElement)?.blur();
    renderAccount();
    $("profile-status").textContent = "Profile saved.";
  } catch (caught) {
    const error = /** @type {ApiError} */ (caught);
    if (!error.field || !fieldError("profile", error.field, error.message)) $("profile-status").textContent = error.message;
  } finally {
    renderAccountButtons();
  }
}

/** @param {SubmitEvent} event */
async function changePassword(event) {
  event.preventDefault();
  const form = $("password-form");
  clearFieldErrors(form);
  $("password-status").textContent = "";
  const message = ACCOUNT_RULES.password($("new-password").value);
  if (message) {
    fieldError("new", "password", message);
    $("new-password").focus();
    return;
  }
  $("password-save").disabled = true;
  try {
    await api("/api/account/password", {
      current_password: $("current-password").value, new_password: $("new-password").value,
    });
    $("current-password").value = "";
    $("new-password").value = "";
    renderAccountButtons();
    $("password-status").textContent = "Password changed.";
  } catch (caught) {
    const error = /** @type {ApiError} */ (caught);
    /** @type {[string, string] | [null, null]} */
    const [prefix, field] = error.field === "current_password" ? ["current", "password"]
      : error.field === "new_password" ? ["new", "password"] : [null, null];
    if (!prefix || !fieldError(prefix, field, error.message)) $("password-status").textContent = error.message;
    else $(`${prefix}-password`).focus();
  } finally {
    renderAccountButtons();
  }
}

async function signOut() {
  $("sign-out-button").disabled = true;
  try {
    await api("/api/account/sign-out", {});
    leaveForSignIn("/games");
  } catch (error) {
    $("sign-out-button").disabled = false;
    notice(/** @type {Error} */ (error).message || "Couldn't sign out. Try again.");
  }
}

// The game tabs' one underline: placed under the current tab without motion the first time, then
// slid there (CSS) when the tab changes or the tabs resize.
function positionTabIndicator() {
  const nav = $("game-tabs");
  const bar = $("game-tabs-indicator");
  const current = nav.querySelector("a[aria-current]");
  if (!current || !nav.offsetWidth) {
    bar.hidden = true;
    bar.classList.remove("is-placed");
    nav.classList.remove("has-indicator");
    return;
  }
  const first = bar.hidden;
  bar.hidden = false;
  bar.style.transform = `translateX(${current.offsetLeft}px) scaleX(${current.offsetWidth})`;
  nav.classList.add("has-indicator");
  if (first) requestAnimationFrame(() => bar.classList.add("is-placed"));
}
new ResizeObserver(() => {
  positionTabIndicator();
  // Sideways, the video and the 3D court are sized to the screen under the pinned tabs (app.css).
  const height = /** @type {HTMLElement} */ (document.getElementById("game-tabs")).offsetHeight;
  if (height) document.documentElement.style.setProperty("--game-tabs-height", `${height}px`);
}).observe(/** @type {HTMLElement} */ (document.getElementById("game-tabs")));
// Renaming: the title becomes a field; Save sends the name, Escape or Cancel puts the title back.
function startRename() {
  if (!state.session) return;
  state.renaming = { id: state.session.id };
  $("rename-input").value = state.session.name || "";
  $("rename-error").hidden = true;
  applyAppLayout();
  $("rename-input").focus();
  $("rename-input").select();
}
function stopRename() {
  state.renaming = null;
  applyAppLayout();
  $("rename-button").focus();
}
/** @param {SubmitEvent} event */
async function saveRename(event) {
  event.preventDefault();
  const session = state.session;
  if (!session || state.renaming?.busy) return;
  // The form only shows while a game is being renamed.
  /** @type {{ id: string, busy?: boolean }} */ (state.renaming).busy = true;
  try {
    const { name } = await api(`/api/sessions/${encodeURIComponent(session.id)}/name`, {
      name: $("rename-input").value,
    });
    if (state.session?.id !== session.id) return;
    session.name = name;
    const listed = state.sessions.find((game) => game.id === session.id);
    if (listed) listed.name = name;
    stopRename();
    notice(`Renamed to ${name}.`);
  } catch (error) {
    if (state.renaming) state.renaming.busy = false;
    $("rename-error").textContent = /** @type {Error} */ (error).message || "The game couldn't be renamed. Try again.";
    $("rename-error").hidden = false;
  }
}

async function deleteGame() {
  const session = state.session;
  if (!session || state.deleting) return;
  // The iPhone's words (docs/app-experience.md), for this computer.
  if (!window.confirm(`Delete this game?\n\n${session.name}: the video and its analysis are removed from this computer.`)) return;
  state.deleting = true;
  $("delete-button").disabled = true;
  try {
    await api(`/api/sessions/${encodeURIComponent(session.id)}/delete`, {});
    state.gameSnapshots.delete(session.id);
    // Forget the open game, so Back can't bring it back from memory.
    state.sessions = state.sessions.filter((game) => game.id !== session.id);
    if (state.session?.id === session.id) {
      ++state.generation;
      ++state.reportGeneration;
      ++state.chatGeneration;
      resetCoach();
      clearVideo();
      state.session = null;
      state.report = null;
    }
    await navigate("/games");
    await refreshLibrary();
    notice(`Deleted ${session.name}.`);
  } catch (error) {
    notice(/** @type {Error} */ (error).message || "The game couldn't be deleted. Try again.");
  } finally {
    state.deleting = false;
    $("delete-button").disabled = false;
  }
}

/** @param {string} id @param {string} [tab] */
function gamePath(id, tab = "overview") {
  const key = id === "demo" ? "sample" : id;
  return `/games/${encodeURIComponent(key)}${tab === "overview" ? "" : `/${tab}`}`;
}

/** @returns {Route} */
function readRoute() {
  const path = window.location.pathname.replace(/\/$/, "") || "/";
  if (path === "/" || path === "/games") return { kind: "games" };
  if (path === "/sign-in" || path === "/create-account" || path === "/account") return { kind: /** @type {"sign-in" | "create-account" | "account"} */ (path.slice(1)) };
  const match = /^\/games\/(sample|[a-f0-9]{20})(?:\/(coaching|replay))?$/.exec(path);
  if (!match) return { kind: "missing" };
  return { kind: "game", id: match[1] === "sample" ? "demo" : match[1], tab: match[2] || "overview" };
}

/** @param {string} path @param {boolean} [replace] replace the history entry rather than add one */
async function navigate(path, replace = false) {
  const from = state.route;
  if (window.location.pathname !== path) {
    window.history[replace ? "replaceState" : "pushState"]({}, "", path);
  }
  const opened = await applyRoute();
  $("main").focus({ preventScroll: true });
  const to = /** @type {Route} */ (state.route); // applyRoute has just set it.
  const switchedTab =
    from?.kind === "game" && to.kind === "game" && from.id === to.id && from.tab !== to.tab;
  if (switchedTab) showGameTabs();
  else window.scrollTo({ top: 0, behavior: "instant" });
  return opened;
}

// A game's tabs switch in place rather than jumping to the top of the page. On a phone the
// tab bar moves to the top, so the tab you picked fills the screen (the header would otherwise
// leave the 3D replay's Play button below it); elsewhere the page only moves if you had
// scrolled past the tabs.
const SHORT_SCREEN = window.matchMedia("(max-height: 500px)");
function showGameTabs() {
  const tabs = $("game-tabs");
  if (!tabs || tabs.hidden) return;
  const phone = window.matchMedia("(max-width: 760px)").matches;
  // Once the tab's content has laid out: a shorter tab can pull the page up past the tabs.
  window.requestAnimationFrame(() => {
    if (SHORT_SCREEN.matches) {
      // Sideways, the tabs stay pinned at the top (app.css): the page scrolls until the tab's
      // own content starts just under them, so the video or the 3D court gets the rest of the
      // screen. Scrolling back to the tabs themselves had hidden the player below them again.
      const content = /** @type {HTMLElement} */ (document.querySelector("#workspace .workspace-grid"));
      const gap = parseFloat(getComputedStyle(tabs).marginBottom) || 0;
      const top = content.getBoundingClientRect().top + window.scrollY - tabs.offsetHeight - gap;
      window.scrollTo({ top: Math.max(0, top), behavior: "instant" });
    } else if (phone || tabs.getBoundingClientRect().top < 0) {
      tabs.scrollIntoView({ block: "start", behavior: "instant" });
    }
  });
}
// Turning a phone sideways on a game brings its video or 3D court up to fill the screen.
SHORT_SCREEN.addEventListener("change", (event) => {
  if (event.matches && state.route?.kind === "game" && !$("workspace").hidden) showGameTabs();
});

async function applyRoute() {
  state.route = readRoute();
  state.routeError = "";
  showError("");
  if (state.route.kind === "sign-in" || state.route.kind === "create-account") {
    // Already signed in: the library is the place to be.
    window.history.replaceState({}, "", "/games");
    state.route = { kind: "games" };
  }
  if (state.route.kind === "games" || state.route.kind === "account") {
    $("session-video").pause();
    stopCoachPolling();
    if (state.route.kind === "games") renderLibrary();
    else renderAccount();
    applyAppLayout();
    return true;
  }
  if (state.route.kind === "missing") {
    ++state.generation;
    ++state.reportGeneration;
    ++state.chatGeneration;
    resetCoach();
    clearVideo();
    state.session = null;
    state.report = null;
    state.routeError = "This game link is not valid. Choose a game from your library.";
    applyAppLayout();
    loading(false);
    return false;
  }
  if (state.session?.id === state.route.id) {
    applyAppLayout();
    // Returning to a game resumes a review that kept running while it was closed.
    if (coachRunning()) void loadCoachStatus();
    return true;
  }
  const id = state.route.id;
  return openSession(() => state.temporarySessions.has(id)
    ? Promise.resolve(/** @type {Session} */ (state.temporarySessions.get(id)))
    : api(id === "demo" ? "/api/demo" : `/api/sessions/${encodeURIComponent(id)}`));
}

function applyAppLayout() {
  const route = state.route || { kind: "games" };
  const home = route.kind === "games";
  const accountPage = route.kind === "account";
  const ready = route.kind === "game" && state.session?.id === route.id && !state.routeError;
  const coaching = ready && route.tab === "coaching";
  const replaying = ready && route.tab === "replay";
  // A game is `ready` once it's the open session, so state.session is set wherever it's read.
  const name = ready ? /** @type {Session} */ (state.session).name || "Analyzed game" : "Game";
  // The library shows once its list arrives, without waiting for the rest of startup.
  $("games-page").hidden = !home || !state.libraryLoaded;
  $("account-page").hidden = !accountPage;
  $("workspace").hidden = !ready;
  $("game-unavailable").hidden = !state.routeError;
  $("game-unavailable-copy").textContent = state.routeError;
  $("game-breadcrumb").hidden = home || accountPage;
  $("export-control").hidden = !ready;
  $("export-button").disabled = !state.report || state.reportLoading;
  // One header: the page's place in the app, then its name. A game's header is the game.
  $("page-eyebrow-text").textContent = home ? "YOUR LIBRARY" : accountPage ? "SAVED ON THIS COMPUTER"
    : ready ? gameEyebrow(/** @type {Session} */ (state.session)) : "PICKLEBALL";
  $("page-eyebrow").querySelector(".sport-dot").hidden = home;
  $("page-title").textContent = home ? "Games" : accountPage ? "Account"
    : state.routeError ? "Game unavailable" : name;
  // The sample's name already says so; other synthetic games carry a badge.
  $("demo-badge").hidden = !ready || !/** @type {Session} */ (state.session).is_demo || /** @type {Session} */ (state.session).id === "demo";
  $("page-description").hidden = Boolean(state.routeError);
  // Saved games can be renamed; the sample and browser imports can't.
  const renamable = ready && /^[a-f0-9]{20}$/.test(/** @type {Session} */ (state.session).id) && !/** @type {Session} */ (state.session).is_temporary;
  if (!renamable || state.renaming?.id !== state.session?.id) state.renaming = null;
  $("rename-button").hidden = !renamable || Boolean(state.renaming);
  $("rename-form").hidden = !state.renaming;
  $("page-title").hidden = Boolean(state.renaming);
  // Saved games can be deleted, as on iPhone; the sample and browser imports aren't in the library.
  $("delete-button").hidden = !(ready && /^[a-f0-9]{20}$/.test(/** @type {Session} */ (state.session).id) && !/** @type {Session} */ (state.session).is_temporary);
  $("page-description").textContent = home
    ? "Your game. A clearer picture. A next step."
    : accountPage ? "Your profile, your password, and where your games are saved."
      : coaching ? "Review the evidence. Plan your next session."
        : replaying ? "Watch the whole game from any angle, and see how you moved with the play."
          : "Your replay, measurements, and coaching in one place.";
  document.title = home ? "Games · Vantage" : accountPage ? "Account · Vantage"
    : `${name} · ${coaching ? "Coaching · " : replaying ? "3D replay · " : ""}Vantage`;
  // A game lives inside Games, so Games stays highlighted while one is open.
  $("games-nav").classList.toggle("active", !accountPage);
  if (home) $("games-nav").setAttribute("aria-current", "page");
  else $("games-nav").removeAttribute("aria-current");
  $("account-chip").classList.toggle("active", accountPage);
  if (accountPage) $("account-chip").setAttribute("aria-current", "page");
  else $("account-chip").removeAttribute("aria-current");
  if (ready) {
    for (const tab of ["overview", "replay", "coaching"]) {
      const link = $(`${tab}-tab`);
      link.href = gamePath(/** @type {Session} */ (state.session).id, tab);
      link.classList.toggle("active", route.tab === tab);
      if (route.tab === tab) link.setAttribute("aria-current", "page");
      else link.removeAttribute("aria-current");
    }
    positionTabIndicator();
    $("game-coach-link").href = gamePath(/** @type {Session} */ (state.session).id, "coaching");
    $("replay-link").href = gamePath(/** @type {Session} */ (state.session).id, "replay");
    $("temporary-note").hidden = !/** @type {Session} */ (state.session).is_temporary;
  }
  document.querySelectorAll("[data-game-panel]").forEach((node) => {
    node.hidden = !ready || node.dataset.gamePanel !== route.tab ||
      (node.hasAttribute("data-needs-report") && !state.report);
  });
  $("coaching-error").hidden = !coaching || (!state.reportLoading && !state.reportError);
  $("coaching-error-title").textContent = state.reportLoading ? "Opening your coaching…" : "Coaching couldn't load.";
  $("coaching-error-copy").textContent = state.reportLoading
    ? "Building a review from this game's observations."
    : `${state.reportError} Your video and measured overview are still available.`;
  $("coaching-retry").hidden = state.reportLoading;
  $("workspace").dataset.tab = ready ? route.tab : "";
  // Which page shows, for layouts that differ by page (a game's header shrinks on a sideways phone).
  document.body.dataset.page = home ? "games" : accountPage ? "account" : "game";
  syncLoading();
  // The replay brings its own synced copy of the recording; the main player waits.
  if (replaying) $("session-video").pause();
  globalThis.VantageReplay?.sync({
    active: replaying,
    session: ready ? state.session : null,
    startAt: state.replayStartAt ?? ($("session-video").currentTime || 0),
  });
}

/** Your games, with this page's imports first. @returns {LibraryGame[]} */
function libraryEntries() {
  const saved = new Set(state.sessions.map((game) => game.id));
  const temporary = [...state.temporarySessions.values()].filter((game) => !saved.has(game.id)).map((game) => ({
    ...game, duration_s: game.stats.video.duration_s,
    quality: { status: game.stats.quality.status, coverage: game.stats.quality.ball_detection_coverage },
    has_video: false,
  }));
  return [...temporary, ...state.sessions];
}

/** @param {Session} session */
function gameEyebrow(session) {
  if (session.id === "demo") return "PICKLEBALL · SYNTHETIC FOOTAGE";
  if (session.is_temporary) return "PICKLEBALL · IMPORTED";
  const listed = state.sessions.find((game) => game.id === session.id);
  return `PICKLEBALL · ${listed ? analyzedDate(listed.analyzed_at).toUpperCase() : "ANALYZED GAME"}`;
}

/** @param {string} [value] an ISO 8601 time, if the game has one */
function analyzedDate(value) {
  const date = new Date(/** @type {string} */ (value));
  if (!value || !Number.isFinite(date.getTime())) return "Saved analysis";
  return `Analyzed ${new Intl.DateTimeFormat(undefined, { month: "short", day: "numeric", year: "numeric" }).format(date)}`;
}

/** @param {string} id */
function planSummaryKey(id) {
  return `vantage.coaching.summary.v1.${id}`;
}

/**
 * A game's practice plan progress, as renderProgress saves it.
 * @typedef {{ focus: string, total: number, done: number, nextDrill: string, updatedAt: number }} PlanSummary
 */
/** @param {string} id @returns {PlanSummary | null} */
function readPlanSummary(id) {
  try {
    const parsed = JSON.parse(localStorage.getItem(planSummaryKey(id)) || "null");
    return parsed && typeof parsed === "object" ? parsed : null;
  } catch {
    return null;
  }
}

/** @param {LibraryGame} game */
function gameStatsLine(game) {
  const parts = [];
  if (typeof game.rally_count === "number" && game.rally_count > 0) {
    parts.push(`${game.rally_count} ${game.rally_count === 1 ? "rally" : "rallies"}`);
  }
  if (typeof game.shot_count === "number" && game.shot_count > 0) {
    parts.push(`${game.shot_count} ${game.shot_count === 1 ? "shot" : "shots"}`);
  }
  if (typeof game.quality?.coverage === "number" && game.quality.coverage > 0) {
    parts.push(`${percent(game.quality.coverage)} tracked`);
  }
  return parts.join(" · ");
}

/** @param {LibraryGame[]} games */
function renderReturnFocus(games) {
  const card = $("return-focus");
  const candidates = games
    .map((game) => ({ game, summary: readPlanSummary(game.id) }))
    .filter(({ game, summary }) =>
      (summary && summary.total > 0 && summary.done < summary.total) || Boolean(game.coach_next_focus),
    )
    .sort((a, b) => (b.summary?.updatedAt || 0) - (a.summary?.updatedAt || 0));
  if (!candidates.length) {
    card.hidden = true;
    return;
  }
  const { game, summary } = candidates[0];
  const title = game.coach_next_focus
    ? game.coach_next_focus
    : `Continue practice drill: ${/** @type {PlanSummary} */ (summary).nextDrill || "Your next session plan"}`;
  const detailParts = [game.name || "Recent game"];
  if (summary && summary.total > 0) detailParts.push(`${summary.done} of ${summary.total} drills completed`);
  else if (game.has_coach_review) detailParts.push("From your AI coach review");
  $("return-focus-title").textContent = title;
  $("return-focus-meta").textContent = detailParts.join(" · ");
  $("return-focus-link").href = gamePath(game.id, "coaching");
  card.hidden = false;
}

function renderLibrary() {
  const games = libraryEntries();
  $("games-count").textContent = `${games.length} ${games.length === 1 ? "game" : "games"}`;
  $("games-empty").hidden = games.length > 0 || state.libraryError;
  // An empty library offers the sample in its empty state instead.
  $("sample-link").hidden = !$("games-empty").hidden;
  renderReturnFocus(games);
  replace("games-list", games.map((game) => {
    const card = element("a", "game-card");
    card.href = gamePath(game.id);
    card.dataset.route = "";
    const cover = element("div", "game-cover");
    cover.append(element("div", "card-court"));
    if (typeof game.thumbnail_url === "string" && game.thumbnail_url.startsWith("/media/")) {
      const preview = element("img", "game-thumbnail");
      preview.src = game.thumbnail_url;
      preview.alt = "";
      preview.loading = "lazy";
      preview.addEventListener("error", () => preview.remove(), { once: true });
      cover.append(preview);
    }
    const labels = element("div", "game-cover-labels");
    labels.append(element("span", "game-sport", "PICKLEBALL"));
    if (game.is_demo) labels.append(element("span", "game-tag", "SYNTHETIC"));
    else if (game.is_temporary) labels.append(element("span", "game-tag", "TEMPORARY IMPORT"));
    else if (game.has_coach_review) labels.append(element("span", "game-tag game-tag-positive", "AI REVIEWED"));
    cover.append(labels);
    cover.append(element("span", "game-duration", typeof game.duration_s === "number" ? time(game.duration_s) : "Game analysis"));
    const body = element("div", "game-card-body");
    body.append(element("p", "game-date", game.is_temporary ? "Available in this browser session" : analyzedDate(game.analyzed_at)));
    body.append(element("h3", "game-card-title", game.name || "Analyzed game"));
    const statsLine = gameStatsLine(game);
    if (statsLine) body.append(element("p", "game-card-stats", statsLine));
    const quality = game.quality;
    const support = element("p", "game-card-quality", quality?.status === "insufficient_evidence"
      ? "More ball observations needed" : quality?.status === "limited_evidence"
        ? "Limited tracking evidence" : "Analysis ready to review");
    // A warning dot where evidence is short: a green one read as "healthy" (as on the iPhone).
    const lowEvidence = quality?.status === "insufficient_evidence" || quality?.status === "limited_evidence";
    support.prepend(element("span", lowEvidence ? "status-dot is-warning" : "status-dot"));
    body.append(support);
    const summary = readPlanSummary(game.id);
    const footer = element("div", "game-card-footer");
    if (summary && summary.total > 0 && summary.done > 0) {
      footer.append(
        element(
          "span",
          "game-card-plan",
          summary.done >= summary.total ? "✓ Plan complete" : `${summary.done}/${summary.total} drills done`,
        ),
      );
    } else {
      footer.append(element("span", "", game.has_video ? "Replay + coaching" : "Stats + coaching"));
    }
    footer.append(element("span", "", "Open game →"));
    body.append(footer);
    card.append(cover, body);
    return card;
  }));
}

async function refreshLibrary() {
  try {
    return await loadLibrary();
  } finally {
    if (!state.libraryLoaded) {
      state.libraryLoaded = true;
      applyAppLayout();
    }
  }
}

async function loadLibrary() {
  try {
    const library = await api("/api/sessions");
    state.sessions = library.sessions || [];
    state.libraryError = false;
    $("session-errors").textContent = (library.errors || []).join("\n");
    $("session-errors").hidden = !library.errors?.length;
    renderLibrary();
    return true;
  } catch {
    state.libraryError = true;
    // There's no Refresh button any more, so the message carries its own retry.
    const retry = element("button", "text-button", "Try again");
    retry.type = "button";
    retry.addEventListener("click", () => void refreshLibrary());
    $("session-errors").replaceChildren(
      "Couldn't load your saved games. Check that Vantage is running. ",
      retry,
    );
    $("session-errors").hidden = false;
    renderLibrary();
    return false;
  }
}

/** @param {boolean} active */
function loading(active) {
  document.body.classList.toggle("is-loading", active);
  syncLoading();
  $("export-button").disabled = active || !state.report;
}
// The spinner depends on the route as well as on loading, so route changes re-check it.
function syncLoading() {
  const active = document.body.classList.contains("is-loading");
  $("loading").hidden = !active || Boolean(state.session) || state.route?.kind === "account" ||
    (state.route?.kind === "games" && state.libraryLoaded);
  $("loading-copy").textContent = state.booting ? "Opening your games…" : "Opening your game…";
}

function rememberCurrentGame() {
  if (!state.session) return;
  state.gameSnapshots.set(state.session.id, {
    session: state.session, report: state.report, focus: state.focus,
    history: [...state.history],
    // Keep the completed transcript independently of the bounded provider history.
    // An in-flight question is retriable, so don't restore it without its answer.
    chatEntries: state.chatBusy ? state.chatEntries.slice(0, -1) : [...state.chatEntries],
    videoFile: state.videoFile, videoTime: $("session-video").currentTime || 0,
    // Shown immediately on return, then refreshed from the server.
    coachStatus: currentCoachStatus(), coachReceivedAt: coach.receivedAt,
  });
}

/** @param {() => Promise<Session>} fetchSession */
async function openSession(fetchSession) {
  rememberCurrentGame();
  const generation = ++state.generation;
  ++state.reportGeneration;
  ++state.chatGeneration;
  resetCoach();
  clearVideo();
  state.session = null;
  state.report = null;
  state.reportLoading = false;
  state.reportError = "";
  state.focus = "consistency";
  state.bounceFilter = "all";
  state.selectedBounceFrame = null;
  resetChat();
  applyAppLayout();
  loading(true);
  showError("");
  try {
    const session = await fetchSession();
    if (generation !== state.generation) return false;
    state.session = session;
    const previous = state.gameSnapshots.get(session.id);
    const saved = previous && JSON.stringify(previous.session.stats) === JSON.stringify(session.stats) ? previous : null;
    if (saved) {
      state.report = saved.report;
      state.focus = saved.focus;
      state.history = [...saved.history];
      for (const entry of saved.chatEntries) addMessage(entry.role, entry.text, entry.result);
      state.pendingResume = { id: session.id, time: saved.videoTime };
      if (saved.coachStatus) {
        coach.status = saved.coachStatus;
        coach.statusFor = session.id;
        coach.receivedAt = saved.coachReceivedAt;
      }
    }
    render();
    if (saved?.videoFile) {
      state.videoFile = saved.videoFile;
      setVideo(URL.createObjectURL(saved.videoFile), true);
    } else if (session.video_url) setVideo(session.video_url, false);
    loading(false);
    void loadCoachStatus();
    if (!state.report) await loadReport();
    return generation === state.generation;
  } catch (caught) {
    const error = /** @type {ApiError} */ (caught);
    if (generation === state.generation && state.route?.kind === "game") {
      state.routeError = error.status === 404
        ? "This game isn't available. Imported analyses are temporary; import it again or choose a saved game."
        : (error.message || "Could not open this game. Return to Games and try again.");
      applyAppLayout();
    }
    return false;
  } finally {
    if (generation === state.generation) loading(false);
  }
}

/** @param {string} [focus] */
async function loadReport(focus = state.focus) {
  if (!state.session) return false;
  const generation = state.generation;
  const reportGeneration = ++state.reportGeneration;
  state.reportLoading = true;
  state.reportError = "";
  applyAppLayout();
  try {
    const report = await api("/api/report", { stats: state.session.stats, focus });
    if (generation !== state.generation || reportGeneration !== state.reportGeneration) return false;
    state.report = report;
    state.focus = focus;
    render();
    return true;
  } catch (error) {
    if (generation === state.generation && reportGeneration === state.reportGeneration) {
      state.reportError = /** @type {Error} */ (error).message || "Please try again.";
    }
    return false;
  } finally {
    if (generation === state.generation && reportGeneration === state.reportGeneration) {
      state.reportLoading = false;
      applyAppLayout();
    }
  }
}

/** @param {string} focus */
async function setFocus(focus) {
  if (!state.session || (focus === state.focus && !state.reportLoading)) return;
  // Local answers depend on the focus; the AI coach conversation does not.
  if (!coachChatActive()) {
    ++state.chatGeneration;
    resetChat();
  }
  await loadReport(focus);
}

/** The open game's evidence, from its report once there is one. @returns {GameQuality} */
function qualityForGame() {
  if (state.report) return state.report.quality;
  const quality = /** @type {Session} */ (state.session).stats.quality;
  const coverage = quality.ball_detection_coverage;
  const status = coverage === 0 ? "insufficient_evidence" : quality.status;
  return { status, coverage, warnings: quality.warnings || [],
    label: status === "insufficient_evidence" ? "Insufficient evidence" : status === "limited_evidence" ? "Limited evidence" : "Estimated observations" };
}

// render() runs once a game is open (openSession, loadReport).
function render() {
  const { session, report } = /** @type {State & { session: Session }} */ (state);
  $("sample-note").hidden = !session.is_demo;
  // The sample's footage is synthetic, so no video matches it: its card opens the 3D replay instead.
  const sample = session.id === "demo";
  syncVideoButton();
  $("video-attach-trigger").setAttribute(
    "aria-label",
    sample ? "Watch the sample game in the 3D replay" : "Add matching video to review this session",
  );
  $("video-empty-copy").textContent = sample ? "Watch it in 3D" : "Add matching video";
  $("video-duration").textContent = `${time(session.stats.video?.duration_s)} analysis`;
  $("video-coverage").textContent = `${percent(qualityForGame().coverage)} of frames observed`;
  document.querySelectorAll("[data-focus]").forEach((button) => {
    button.setAttribute("aria-pressed", String(button.dataset.focus === state.focus));
  });
  renderMetrics();
  renderCourt();
  renderQuality();
  if (report) {
    $("report-headline").textContent = report.headline;
    $("report-summary").textContent = report.summary;
    renderInsights();
    renderMoments();
    renderDrills();
  }
  renderCoach();
  renderAIMode();
  applyAppLayout();
}

/** @returns {Metric[]} */
function overviewMetrics() {
  const stats = /** @type {Session} */ (state.session).stats;
  const quality = qualityForGame();
  const supported = quality.status !== "insufficient_evidence";
  // With too little of the ball seen (limited evidence: under 30% of frames, as the report reads
  // older stats too), a count of zero would only mean the ball was missed, as four players
  // rallying read "0 rallies": it reads "—" and says why, as the report (coaching.py) does.
  const limited = quality.status === "limited_evidence" || number(quality.coverage) < 0.3;
  const count = (/** @type {number} */ value, /** @type {string} */ detail) => supported && !(limited && value === 0)
    ? { value, detail } : { value: null, detail: "Too little ball tracking to count" };
  return [
    { label: "Estimated rallies", ...count(stats.rally_count, "Grouped by ball loss or inactivity") },
    { label: "Net crossings", ...count(stats.shot_count, "Supported projected crossings") },
    { label: "Ball observed", value: percent(stats.quality.ball_detection_coverage), detail: "Share of frames with ball evidence" },
    { label: "Projected speed", value: supported && typeof stats.avg_ball_speed_kmh === "number" ? Math.round(stats.avg_ball_speed_kmh * 10) / 10 : null, unit: "km/h", detail: "Court-plane estimate" },
  ];
}

function renderMetrics() {
  replace(
    "metric-grid",
    (state.report?.metrics || overviewMetrics()).map((metric) => {
      const card = element("div", "metric");
      card.append(element("div", "metric-label", metric.label));
      const value = element("div", "metric-value", metric.value ?? "—");
      if (metric.unit) value.append(element("span", "", metric.unit));
      card.append(
        value,
        element("div", "metric-detail", metric.detail || "Session estimate"),
      );
      return card;
    }),
  );
}

/** @param {Bounce} bounce */
function isCloseBounce(bounce) {
  return (bounce.quality_flags || []).some((flag) => /boundary|uncertain/.test(flag));
}

/** @param {Bounce} bounce */
function bounceZoneLabel(bounce) {
  const [x, y] = bounce.court;
  const edgeDist = Math.min(Math.abs(x), Math.abs(6.1 - x), Math.abs(y), Math.abs(13.41 - y));
  const half = y < 6.705 ? "Near half" : "Far half";
  const inKitchen = y >= 4.575 && y <= 8.835 && x >= 0 && x <= 6.1;
  const zone = bounce.call === "OUT" ? "Outside boundary" : inKitchen ? `${half} · kitchen` : `${half} · court`;
  return `${zone} · ${edgeDist.toFixed(1)} m from line`;
}

/** @param {Bounce} bounce */
function watchBounce(bounce) {
  const start = Math.max(0, number(bounce.time_s) - 1);
  if (state.hasVideo) {
    reviewMoment({
      start_s: start,
      end_s: number(bounce.time_s) + 1.5,
      title: `Bounce candidate (${bounce.call || "location"})`,
    });
    return;
  }
  if (!state.session?.is_temporary) {
    void navigate(gamePath(/** @type {Session} */ (state.session).id, "replay")).then(() => {
      setTimeout(() => {
        globalThis.VantageReplay?.seek(start);
        globalThis.VantageReplay?.play(true);
      }, 150);
    });
    notice(`Inspecting ${time(bounce.time_s)} bounce in 3D replay.`);
    return;
  }
  reviewMoment({
    start_s: start,
    end_s: number(bounce.time_s) + 1.5,
    title: `Bounce candidate (${bounce.call || "location"})`,
  });
}

function renderCourt() {
  const supported = qualityForGame().status !== "insufficient_evidence";
  const candidates = (
    supported ? /** @type {Session} */ (state.session).stats.in_out_calls || [] : []
  ).filter(
    (bounce) =>
      Array.isArray(bounce.court) &&
      bounce.court.length === 2 &&
      bounce.court.every(
        (coordinate) =>
          typeof coordinate === "number" && Number.isFinite(coordinate),
      ) &&
      bounce.court[0] >= -0.8 &&
      bounce.court[0] <= 6.9 &&
      bounce.court[1] >= -0.8 &&
      bounce.court[1] <= 14.21,
  );
  const counts = {
    all: candidates.length,
    in: candidates.filter((b) => b.call !== "OUT" && !isCloseBounce(b)).length,
    out: candidates.filter((b) => b.call === "OUT" && !isCloseBounce(b)).length,
    close: candidates.filter(isCloseBounce).length,
  };
  const filterDefs = /** @type {[string, string, number][]} key, label, count */ ([
    ["all", "All", counts.all],
    ["in", "Inside", counts.in],
    ["out", "Outside", counts.out],
    ["close", "Close calls", counts.close],
  ]).filter(([key, , count]) => key === "all" || count > 0);
  if (!filterDefs.some(([key]) => key === state.bounceFilter)) {
    state.bounceFilter = "all";
  }
  replace(
    "court-filters",
    candidates.length
      ? filterDefs.map(([key, label, count]) => {
          const btn = element("button", "court-filter");
          btn.type = "button";
          btn.setAttribute("aria-pressed", String(state.bounceFilter === key));
          btn.append(document.createTextNode(label), element("span", "", String(count)));
          btn.addEventListener("click", () => {
            state.bounceFilter = key;
            renderCourt();
          });
          return btn;
        })
      : [],
  );
  const visible = candidates.filter((bounce) => {
    if (state.bounceFilter === "in") return bounce.call !== "OUT" && !isCloseBounce(bounce);
    if (state.bounceFilter === "out") return bounce.call === "OUT" && !isCloseBounce(bounce);
    if (state.bounceFilter === "close") return isCloseBounce(bounce);
    return true;
  });
  if (
    state.selectedBounceFrame !== null &&
    !visible.some((b) => b.frame_index === state.selectedBounceFrame)
  ) {
    state.selectedBounceFrame = visible[0]?.frame_index ?? null;
  }
  const ns = "http://www.w3.org/2000/svg";
  const dots = visible.map((bounce) => {
    const cx = bounce.court[0];
    const cy = 13.41 - bounce.court[1];
    const selected = bounce.frame_index === state.selectedBounceFrame;
    const close = isCloseBounce(bounce);
    const group = document.createElementNS(ns, "g");
    group.setAttribute("class", selected ? "court-dot-group is-selected" : "court-dot-group");
    group.setAttribute("tabindex", "0");
    group.setAttribute("role", "button");
    const callText = close ? `Close call (${bounce.call})` : bounce.call === "OUT" ? "Outside" : "Inside";
    group.setAttribute("aria-label", `${time(bounce.time_s)} · ${callText}`);

    const hit = document.createElementNS(ns, "circle");
    hit.setAttribute("cx", cx);
    hit.setAttribute("cy", cy);
    hit.setAttribute("r", "0.34");
    hit.setAttribute("fill", "transparent");
    hit.setAttribute("class", "court-dot-hit");

    const halo = document.createElementNS(ns, "circle");
    halo.setAttribute("cx", cx);
    halo.setAttribute("cy", cy);
    halo.setAttribute("r", "0.26");
    halo.setAttribute("class", "court-dot-halo");

    const dot = document.createElementNS(ns, "circle");
    dot.setAttribute("cx", cx);
    dot.setAttribute("cy", cy);
    dot.setAttribute("r", "0.14");
    // Coloured by the stylesheet, with the same tokens as the legend, in light and dark.
    dot.setAttribute("class", bounce.call === "OUT" ? "court-map-landing out" : "court-map-landing");
    dot.setAttribute("stroke-width", "0.055");
    if (close) dot.setAttribute("opacity", "0.55");

    const selectBounce = () => {
      state.selectedBounceFrame = bounce.frame_index;
      renderCourt();
    };
    group.addEventListener("click", selectBounce);
    group.addEventListener("keydown", (event) => {
      if (event.key === "Enter" || event.key === " ") {
        event.preventDefault();
        selectBounce();
      }
    });
    const title = document.createElementNS(ns, "title");
    title.textContent = `Bounce candidate at ${time(bounce.time_s)} · ${callText}`;
    group.append(hit, halo, dot, title);
    return group;
  });
  replace("court-dots", dots);

  const activeBounce = visible.find((b) => b.frame_index === state.selectedBounceFrame) || null;
  const inspector = $("court-selected");
  inspector.hidden = !candidates.length;
  if (activeBounce) {
    const close = isCloseBounce(activeBounce);
    const heading = `${time(activeBounce.time_s)} · ${close ? `Close call (projected ${activeBounce.call})` : `Projected ${activeBounce.call}`}`;
    const meta = element("div", "court-selected-meta");
    meta.append(element("strong", "", heading), element("span", "", bounceZoneLabel(activeBounce)));
    const action = element(
      "button",
      "court-selected-play",
      state.hasVideo ? `Watch at ${time(Math.max(0, activeBounce.time_s - 1))} ↗` : "Inspect in 3D ↗",
    );
    action.type = "button";
    action.addEventListener("click", () => watchBounce(activeBounce));
    inspector.classList.remove("court-selected-empty");
    inspector.replaceChildren(meta, action);
  } else if (candidates.length) {
    inspector.classList.add("court-selected-empty");
    inspector.textContent = "Select any mark on the court to check its timestamp and replay the bounce.";
  }

  $("court-caption").textContent = candidates.length
    ? `${visible.length} of ${candidates.length} estimated landings shown`
    : "No supported bounce locations";
}

// The report's sections run only with a report (render, setVideo).
function renderInsights() {
  const insights = /** @type {CoachingReport} */ (state.report).insights || [];
  replace(
    "insights",
    insights.length
      ? insights.map((insight, index) => {
          const card = element("article", "insight");
          card.id = `insight-${insight.id}`;
          card.append(
            element(
              "span",
              "insight-number",
              String(index + 1).padStart(2, "0"),
            ),
          );
          const content = element("div", "insight-content");
          content.append(
            element("h3", "", insight.title),
            element("p", "", insight.body),
          );
          if (insight.evidence?.length) {
            const evidence = element("div", "evidence-pills");
            insight.evidence.forEach((item) =>
              evidence.append(
                element(
                  "span",
                  "evidence-pill",
                  `${item.label}: ${item.value}`,
                ),
              ),
            );
            content.append(evidence);
          }
          if (insight.moment_id) {
            const moment = /** @type {CoachingReport} */ (state.report).moments.find(
              (item) => item.id === insight.moment_id,
            );
            if (moment) {
              const button = element(
                "button",
                "insight-link",
                `Review at ${time(moment.start_s)} ↗`,
              );
              button.type = "button";
              button.addEventListener("click", () => reviewMoment(moment));
              content.append(button);
            }
          }
          card.append(content);
          return card;
        })
      : [
          element(
            "p",
            "empty-message",
            "There isn’t enough evidence for a session pattern yet. Try the recording and review steps below.",
          ),
        ],
  );
}

function renderMoments() {
  const moments = /** @type {CoachingReport} */ (state.report).moments || [];
  replace(
    "moments",
    moments.length
      ? moments.map((moment) => {
          const row = element("article", "moment");
          row.id = `moment-${moment.id}`;
          const description = element("div");
          description.append(
            element("h3", "", moment.title),
            element("p", "", moment.reason),
          );
          const button = element("button", "moment-action", "▷");
          button.type = "button";
          // Named by what it does, then the moment: "Review " in front of a title that's already
          // an action read "Review Review a candidate landing", and some titles aren't actions
          // ("Rally 3 · 14 estimated crossings").
          const action = state.hasVideo ? "Play" : replaysWithoutVideo() ? "Show in the 3D replay" : "Add video to review";
          button.setAttribute("aria-label", `${action}: ${moment.title}, ${time(moment.start_s)}`);
          button.title = state.hasVideo
            ? "Play this moment"
            : replaysWithoutVideo()
              ? "Show this moment in the 3D replay"
              : "Attach video to review this moment";
          button.addEventListener("click", () => reviewMoment(moment));
          row.append(
            element("span", "moment-time", time(moment.start_s)),
            description,
            button,
          );
          return row;
        })
      : [
          element(
            "p",
            "empty-message",
            "No reliable moments to highlight from this analysis. You can still attach the video for your own review.",
          ),
        ],
  );
}

function planKey() {
  return `vantage.coaching.plan.v2.${/** @type {Session} */ (state.session).id}.${state.focus}`;
}

function renderDrills() {
  try {
    const saved = JSON.parse(localStorage.getItem(planKey()) || "[]");
    state.completed = new Set(
      Array.isArray(saved) ? saved.filter((id) => typeof id === "string") : [],
    );
  } catch {
    state.completed = new Set();
  }
  const drills = /** @type {CoachingReport} */ (state.report).drills || [];
  replace(
    "drills",
    drills.map((drill, index) => {
      const article = element("article", "drill");
      const heading = element("div", "drill-title");
      const checkbox = element("input");
      checkbox.type = "checkbox";
      checkbox.id = `drill-${index}`;
      checkbox.checked = state.completed.has(drill.id);
      const label = element("label", "", drill.title);
      label.htmlFor = checkbox.id;
      checkbox.addEventListener("change", () => {
        if (checkbox.checked) state.completed.add(drill.id);
        else state.completed.delete(drill.id);
        try {
          localStorage.setItem(planKey(), JSON.stringify([...state.completed]));
        } catch {
          notice(
            "Your browser could not save this checklist. You can still export it.",
          );
        }
        renderProgress();
      });
      heading.append(
        checkbox,
        label,
        element("span", "drill-minutes", `${drill.minutes} MIN`),
      );
      const body = element("div", "drill-body");
      body.append(element("p", "drill-why", drill.why));
      const details = element("details");
      if (index === 0) details.open = true;
      details.append(element("summary", "", "How to practice"));
      const steps = element("ol");
      (drill.steps || []).forEach((step) =>
        steps.append(element("li", "", step)),
      );
      details.append(
        steps,
        element("p", "drill-target", `Aim for: ${drill.target}`),
      );
      body.append(details);
      article.append(heading, body);
      return article;
    }),
  );
  const minutes = drills.reduce(
    (total, drill) => total + number(drill.minutes),
    0,
  );
  $("plan-duration").textContent = `${minutes} MIN PLAN`;
  renderProgress();
}

function renderProgress() {
  const drills = /** @type {CoachingReport} */ (state.report).drills || [];
  const done = drills.filter((drill) => state.completed.has(drill.id)).length;
  $("plan-progress").textContent =
    `${done} of ${drills.length} drills completed${done === drills.length && done ? " · Nice work." : ""}`;
  if (state.session && state.session.id !== "demo" && !state.session.is_temporary && drills.length) {
    const nextIncomplete = drills.find((drill) => !state.completed.has(drill.id));
    try {
      localStorage.setItem(
        planSummaryKey(state.session.id),
        JSON.stringify({
          focus: state.focus,
          total: drills.length,
          done,
          nextDrill: nextIncomplete?.title || drills[0]?.title || "",
          updatedAt: Date.now(),
        }),
      );
    } catch {
      /* Summary badge is optional if browser storage is full. */
    }
  }
}

function renderQuality() {
  const quality = qualityForGame();
  $("quality-label").textContent = quality.label;
  $("quality-copy").textContent =
    `${percent(quality.coverage)} of video frames have an observed ball. Coverage describes visibility, not the accuracy of a shot or bounce call.`;
  replace(
    "quality-warnings",
    (quality.warnings || []).map((warning) => element("li", "", warning)),
  );
  $("quality-note").textContent =
    quality.status === "insufficient_evidence"
      ? "This session needs more ball observations. Start with the recording guidance; zero estimates don’t mean there was no play."
      : quality.status === "limited_evidence"
        ? "The ball is visible in a limited share of frames. Use these suggestions as a starting point for video review."
        : "These patterns come from observed ball movement. Check the video before treating an estimate as a finding.";
  $("coverage-value").textContent = percent(quality.coverage);
  $("coverage-bar").style.width = percent(quality.coverage);
}

function renderSuggestions() {
  const questions = coachChatActive()
    ? COACH_SUGGESTIONS
    : (state.report?.suggested_questions || []).slice(0, 3);
  replace(
    "suggested-questions",
    questions.map((question) => {
      const button = element("button", "suggestion");
      button.type = "button";
      button.append(element("span", "", question), element("span", "", "↗"));
      button.disabled = state.chatBusy;
      button.addEventListener("click", () => {
        $("chat-input").value = question;
        submitQuestion(question);
      });
      return button;
    }),
  );
  $("chat-log").querySelectorAll(".ai-follow-up").forEach((/** @type {HTMLButtonElement} */ button) => {
    button.disabled = state.chatBusy;
  });
  renderMomentControls();
}

/** Who a text chat provider is, as the chat names it. @param {string | undefined} provider */
function aiProviderName(provider) {
  return provider === "codex" ? "ChatGPT plan · Codex" : "OpenAI";
}

function chatModeKey() {
  return coachChatActive() ? `coach:${/** @type {CoachEngine} */ (coachEngine()).id}` : "local";
}

function renderAIMode() {
  const coachChat = coachChatActive();
  coach.chatMode = chatModeKey();
  $("ai-option").hidden = !state.aiAvailable || coachChat;
  if (!state.aiAvailable) $("use-ai").checked = false;
  const useAI = !coachChat && state.aiAvailable && $("use-ai").checked;
  const engine = coachChat ? /** @type {CoachEngine} */ (coachEngine()).label : "";
  const label = coachChat
    ? `AI coach · ${engine}`
    : useAI ? `AI responses · ${aiProviderName(state.aiProvider)}` : "Session guide · local";
  $("ai-option-copy").textContent = state.aiProvider === "codex"
    ? "Sends session evidence and this conversation to ChatGPT, through your ChatGPT plan's Codex sign-in. Your video stays here."
    : "Sends session evidence and this conversation to OpenAI. Your video stays here.";
  $("coach-mode").replaceChildren(
    element("span", "status-dot"),
    document.createTextNode(label),
  );
  $("chat-footnote").textContent = coachChat
    ? `Sends your question, recent chat, and still frames to ${engine}. AI can make mistakes — check the video.`
    : useAI
      ? "AI can make mistakes. Check the session evidence."
      : "Fixed session guide · no generated AI responses.";
  // The AI coach answers from the video, so it doesn't wait for the local report.
  $("coach-card").toggleAttribute("data-needs-report", !coachChat);
  $("coach-moment-option").hidden = !coachChat;
  $("coach-intro-title").textContent = coachChat
    ? "Talk it through with your coach."
    : "A focus for your next game.";
  $("coach-intro-copy").textContent = coachChat
    ? "Your coach can look at frames from the video. Pause on a moment and ask what to improve."
    : "Ask about the session, review a moment, or find a drill to work on.";
  $("chat-input").placeholder = coachChat
    ? "Ask your coach about this game…"
    : "Ask about your session…";
  renderSuggestions();
}

function resetChat() {
  state.history = [];
  state.chatEntries = [];
  state.chatBusy = false;
  replace("chat-log", []);
  $("chat-input").value = "";
  $("chat-input").disabled = false;
  $("send-button").disabled = false;
  $("chat-error").hidden = true;
}

/** @param {string} role "user" or "assistant" @param {string} text @param {ChatResult} [result] */
function addMessage(role, text, result) {
  state.chatEntries.push({ role, text, result });
  const coachAnswer = result?.source === "ai-coach";
  const message = element("div", `chat-message ${role}`);
  message.append(
    element(
      "div",
      "message-label",
      role === "user"
        ? "You"
        : coachAnswer
          ? `AI coach · ${result.engine_label || "AI"}`
          : result?.source === "openai" || result?.source === "codex"
            ? ["AI coach", aiProviderName(result.source === "codex" ? "codex" : "openai-api"),
              cleanText(result.model)].filter(Boolean).join(" · ")
            : "Session guide · local",
    ),
  );
  message.append(element("div", "message-body", text));
  if (coachAnswer) appendCoachExtras(message, role, result);
  if (result?.warning)
    message.append(element("p", "message-warning", result.warning));
  if (result?.evidence_ids?.length) {
    const evidence = element("div", "message-evidence");
    result.evidence_ids.forEach((id) => {
      // Answers that cite evidence come from the report (submitQuestion).
      const insight = /** @type {CoachingReport} */ (state.report).insights.find((item) => item.id === id);
      const moment = /** @type {CoachingReport} */ (state.report).moments.find((item) => item.id === id);
      if (!insight && !moment) return;
      const button = element("button", "", /** @type {Insight | Moment} */ (insight || moment).title);
      button.type = "button";
      button.addEventListener("click", () => {
        const node = $(insight ? `insight-${id}` : `moment-${id}`);
        if (!node) return;
        node.scrollIntoView({ behavior: "smooth", block: "center" });
        node.classList.remove("highlight");
        requestAnimationFrame(() => node.classList.add("highlight"));
      });
      evidence.append(button);
    });
    message.append(evidence);
  }
  $("chat-log").append(message);
  $("chat-log").scrollTop = $("chat-log").scrollHeight;
  return message;
}

/** @param {string} raw @param {{ moment?: boolean }} [options] */
async function submitQuestion(raw, options) {
  if (coachChatActive()) return submitCoachQuestion(raw, options);
  const question = raw.trim();
  if (!question || !state.session || !state.report || state.chatBusy) return;
  if (question.length > 2000) {
    $("chat-error").textContent = "Keep your question under 2,000 characters.";
    $("chat-error").hidden = false;
    return;
  }
  const generation = state.generation;
  const chatGeneration = ++state.chatGeneration;
  state.chatBusy = true;
  $("chat-error").hidden = true;
  $("chat-input").value = "";
  $("chat-input").disabled = true;
  $("send-button").disabled = true;
  renderSuggestions();
  const userMessage = addMessage("user", question);
  const pending = element(
    "div",
    "pending-message",
    "Looking at the session evidence…",
  );
  $("chat-log").append(pending);
  $("chat-log").scrollTop = $("chat-log").scrollHeight;
  try {
    const result = await api("/api/chat", {
      stats: state.session.stats,
      focus: state.focus,
      message: question,
      history: state.history.slice(-12).map((item) => ({
        role: item.role,
        content: item.content.slice(0, 2000),
      })),
      use_ai: state.aiAvailable && $("use-ai").checked,
    }, { timeoutMs: 60_000 }); // The ChatGPT plan's answers can take up to 45 seconds.
    if (
      generation !== state.generation ||
      chatGeneration !== state.chatGeneration
    )
      return;
    pending.remove();
    addMessage("assistant", result.answer, result);
    state.history.push(
      { role: "user", content: question },
      { role: "assistant", content: result.answer },
    );
    state.history = state.history.slice(-12);
  } catch (error) {
    if (
      generation !== state.generation ||
      chatGeneration !== state.chatGeneration
    )
      return;
    pending.remove();
    userMessage.remove();
    state.chatEntries.pop();
    $("chat-input").value = question;
    $("chat-error").textContent =
      /** @type {Error} */ (error).message || "Could not get an answer. Please try again.";
    $("chat-error").hidden = false;
  } finally {
    if (
      generation === state.generation &&
      chatGeneration === state.chatGeneration
    ) {
      state.chatBusy = false;
      $("chat-input").disabled = false;
      $("send-button").disabled = false;
      renderSuggestions();
      $("chat-input").focus({ preventScroll: true });
    }
  }
}

// Change video is for a game without a recording of its own: an imported analysis, whose video
// stays on your computer. A saved game plays the very recording it was analyzed from, so swapping
// in another file could only put the wrong video under its timestamps. If that recording won't
// play, the button comes back so a copy can stand in.
function syncVideoButton() {
  const session = state.session;
  const ownRecording = Boolean(session?.video_url) && !state.videoFailed && !state.videoURL;
  $("video-button").hidden = !session || session.id === "demo" || ownRecording;
}

function clearVideo() {
  const video = $("session-video");
  video.pause();
  video.removeAttribute("src");
  video.load();
  globalThis.VantageOverlay?.clear?.();
  if (state.videoURL) URL.revokeObjectURL(state.videoURL);
  state.videoURL = null;
  state.videoFile = null;
  state.pendingResume = null;
  state.hasVideo = false;
  state.videoFailed = false;
  state.pendingSeek = null;
  $("video-status").textContent = "";
  $("video-container").hidden = true;
  $("video-empty").hidden = false;
  $("video-button").textContent = "+ Add video";
}

/** @param {string} url @param {boolean} local a video chosen on this computer, as an object URL */
function setVideo(url, local) {
  if (
    !local &&
    !(typeof url === "string" && url.startsWith("/") && !url.startsWith("//"))
  )
    return;
  if (state.videoURL) URL.revokeObjectURL(state.videoURL);
  state.videoURL = local ? url : null;
  state.hasVideo = true;
  // A copy chosen after the game's own recording failed leaves Change video there for another try.
  if (!local) state.videoFailed = false;
  // iPhone Safari draws no frame for a video it has only loaded the metadata of, so the game's
  // video showed as an empty dark box until played. Asking for a start a millisecond in (a media
  // fragment, never sent to the server) makes it decode and show the first frame.
  $("session-video").src = local ? url : `${url}#t=0.001`;
  $("video-empty").hidden = true;
  $("video-container").hidden = false;
  $("video-button").textContent = "Change video";
  syncVideoButton();
  $("video-status").textContent = local
    ? "Local video · match it to this analysis for accurate timestamps."
    : "Session video · timestamps match the analyzed recording.";
  if (state.report) renderMoments();
  // A saved game's own recording gets its detection overlay drawn live; a file picked here
  // might not be the analyzed recording, so it plays as it is.
  globalThis.VantageOverlay?.show?.(local ? null : state.session?.overlay_url);
}

/** @param {ReviewMoment} moment */
function seekVideo(moment) {
  const video = $("session-video");
  const start = Math.max(0, number(moment.start_s));
  if (Number.isFinite(video.duration) && start >= video.duration) {
    $("video-status").textContent =
      "This moment falls outside the attached video. Choose the video used for this analysis.";
    state.pendingSeek = null;
    return;
  }
  video.currentTime = start;
  $("video-status").textContent =
    `${time(moment.start_s)}–${time(moment.end_s)} · ${moment.title}`;
  state.pendingSeek = null;
  video.play().catch(() => {
    /* Browser autoplay policy may require the play control. */
  });
}

// Without its recording, a game can still show a moment in the 3D replay, which rebuilds the play
// from the analysis: the sample game has no video at all, so asking for "the video used for this
// analysis" sent people to a file picker for a video that doesn't exist. Imported analyses have
// neither a recording nor a replay, so they still ask for the video.
function replaysWithoutVideo() {
  return Boolean(state.session) && !state.hasVideo && !/** @type {Session} */ (state.session).is_temporary;
}

/** @param {ReviewMoment} moment */
async function replayMoment(moment) {
  const start = Math.max(0, number(moment.start_s));
  const id = /** @type {Session} */ (state.session).id;
  state.replayStartAt = start;
  await navigate(gamePath(id, "replay"));
  state.replayStartAt = null;
  // A replay opened for the first time starts at `start` once it's built; one already built
  // seeks there now. Either way, the moment plays.
  const replay = globalThis.VantageReplay;
  if (!replay) return;
  const deadline = performance.now() + 15000;
  while (!replay.ready() && performance.now() < deadline) {
    await new Promise((resolve) => { setTimeout(resolve, 100); });
  }
  // Only in this game's replay: someone may have opened another game while it was building.
  const route = /** @type {{ id?: string, tab?: string }} */ (readRoute());
  if (!replay.ready() || route.tab !== "replay" || route.id !== id) return;
  replay.seek(start);
  replay.play(true);
}

/** @param {ReviewMoment} moment */
function reviewMoment(moment) {
  if (replaysWithoutVideo()) {
    void replayMoment(moment);
    return;
  }
  $("playback").scrollIntoView({ behavior: "smooth", block: "start" });
  state.pendingSeek = moment;
  if (!state.hasVideo) {
    notice("Choose the video used for this analysis to review this moment.");
    $("video-file").click();
  } else if ($("session-video").readyState >= 1) seekVideo(moment);
}

// A report belongs to the open game, so state.session is set here.
function exportReport() {
  if (!state.report) return;
  const format = $("export-format").value;
  const report = state.report;
  const review = coachReview();
  /** @type {CoachingReport & { session_name: string, is_demo: boolean, completed_drill_ids: string[], ai_review?: CoachReview }} */
  const exported = {
    ...report,
    session_name: /** @type {Session} */ (state.session).name,
    is_demo: Boolean(/** @type {Session} */ (state.session).is_demo),
    completed_drill_ids: report.drills
      .filter((drill) => state.completed.has(drill.id))
      .map((drill) => drill.id),
  };
  if (review) exported.ai_review = review;
  let content;
  if (format === "json") content = JSON.stringify(exported, null, 2) + "\n";
  else {
    const lines = [
      "VANTAGE · COACHING REPORT",
      /** @type {Session} */ (state.session).name,
      /** @type {Session} */ (state.session).is_demo ? "SYNTHETIC SAMPLE — not a real session" : "",
      `Focus: ${state.focus}`,
      "",
      report.headline,
      report.summary,
      "",
      "SESSION MEASUREMENTS",
    ];
    report.metrics.forEach((metric) =>
      lines.push(
        `${metric.label}: ${metric.value ?? "—"} ${metric.unit || ""} — ${metric.detail || "Session estimate"}`,
      ),
    );
    lines.push("", "INSIGHTS");
    report.insights.forEach((insight) => {
      lines.push("", insight.title, insight.body);
      insight.evidence.forEach((item) =>
        lines.push(`  ${item.label}: ${item.value}`),
      );
    });
    lines.push("", "REVIEW MOMENTS");
    report.moments.forEach((moment) =>
      lines.push(
        `${time(moment.start_s)}–${time(moment.end_s)} · ${moment.title}`,
        moment.reason,
      ),
    );
    lines.push("", "PRACTICE PLAN");
    report.drills.forEach((drill) => {
      lines.push(
        "",
        `[${state.completed.has(drill.id) ? "x" : " "}] ${drill.title} · ${drill.minutes} minutes`,
        drill.why,
      );
      drill.steps.forEach((step, index) =>
        lines.push(`  ${index + 1}. ${step}`),
      );
      lines.push(`Aim for: ${drill.target}`);
    });
    if (review) lines.push(...coachReviewLines(review));
    lines.push(
      "",
      "EVIDENCE & LIMITATIONS",
      `${report.quality.label} · ${percent(report.quality.coverage)} ball observation coverage`,
      ...report.quality.warnings,
      "Session-level estimates across both sides; no identified player, verified technique, or official point/error attribution.",
    );
    content = lines.join("\n") + "\n";
  }
  const blob = new Blob([content], {
    type: format === "json" ? "application/json" : "text/plain;charset=utf-8",
  });
  const url = URL.createObjectURL(blob);
  const anchor = element("a");
  anchor.href = url;
  // Named for the game, so reports from different games don't all save as the same file.
  const slug =
    /** @type {Session} */ (state.session).name
      .normalize("NFKD")
      .replace(/[\u0300-\u036f]/g, "")
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, "-")
      .replace(/^-+|-+$/g, "")
      .slice(0, 60) || "game";
  anchor.download = `vantage-report-${slug}.${format === "json" ? "json" : "txt"}`;
  document.body.append(anchor);
  anchor.click();
  anchor.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
  notice(review
    ? "Coaching report exported with your practice checklist and AI coach review."
    : "Coaching report exported with your practice checklist.");
}

// AI video coach: a saved game's review from key-moment stills plus tracking
// estimates, and a chat that can attach the paused video moment. Every string
// from the server is untrusted and is rendered with textContent only.
/** @param {unknown} value @returns {value is Record<string, unknown>} */
function isRecord(value) {
  return Boolean(value) && typeof value === "object" && !Array.isArray(value);
}
/** The objects in a list, if it is one. @param {unknown} value @returns {Record<string, unknown>[]} */
function records(value) {
  return Array.isArray(value) ? value.filter(isRecord) : [];
}
/** @param {unknown} value @returns {string} */
function cleanText(value) {
  return typeof value === "string" ? value.trim() : "";
}
/** A time in the video, in seconds. @param {unknown} value @returns {value is number} */
function validTime(value) {
  return typeof value === "number" && Number.isFinite(value) && value >= 0;
}
/** @param {unknown} value @returns {string | null} */
function mediaURL(value) {
  return typeof value === "string" && value.startsWith("/media/") && !value.includes("..") ? value : null;
}
/** @param {unknown} value seconds */
function coachTime(value) {
  const tenths = Math.max(0, Math.round(number(value) * 10));
  const seconds = Math.floor(tenths / 10);
  return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}.${tenths % 10}`;
}
/** @param {unknown} value an ISO 8601 time, if the server sent one */
function relativeTime(value) {
  const date = new Date(/** @type {string} */ (value));
  if (!value || !Number.isFinite(date.getTime())) return "";
  const seconds = (date.getTime() - Date.now()) / 1000;
  const format = new Intl.RelativeTimeFormat(undefined, { numeric: "auto" });
  for (const [unit, size] of /** @type {[Intl.RelativeTimeFormatUnit, number][]} */ ([["year", 31536000],
    ["month", 2592000], ["week", 604800], ["day", 86400], ["hour", 3600], ["minute", 60]])) {
    if (Math.abs(seconds) >= size) return format.format(Math.round(seconds / size), unit);
  }
  return "just now";
}
/** @param {string} key */
function readStorage(key) {
  try {
    return localStorage.getItem(key) || "";
  } catch {
    return "";
  }
}
/** @param {string} key @param {string} value an empty one removes the key */
function writeStorage(key, value) {
  try {
    if (value) localStorage.setItem(key, value);
    else localStorage.removeItem(key);
  } catch {
    /* Preferences are a convenience; coaching still works without storage. */
  }
}
// Only asked for while a game is open.
function playerKey() {
  return `vantage.coach.player.${/** @type {Session} */ (state.session).id}`;
}

/** @param {{ engines?: unknown, default?: unknown } | undefined} config /api/config's coach (coach_engines.py's configuration) */
function configureCoach(config) {
  coach.configured = isRecord(config);
  coach.engines = /** @type {CoachEngine[]} */ (records(config?.engines).filter((engine) =>
    engine.available === true && typeof engine.id === "string" && cleanText(engine.label)));
  coach.defaultEngine = typeof config?.default === "string" ? config.default : null;
  replace("ai-coach-engine-select", coach.engines.map((engine) => {
    const option = element("option", "", engine.detail ? `${engine.label} · ${engine.detail}` : engine.label);
    option.value = engine.id;
    return option;
  }));
}
/** The coach chosen on this browser, else the server's default. @returns {CoachEngine | null} */
function coachEngine() {
  if (!coach.defaultEngine) return null;
  const saved = readStorage(COACH_ENGINE_KEY);
  return coach.engines.find((engine) => engine.id === saved) ||
    coach.engines.find((engine) => engine.id === coach.defaultEngine) ||
    { id: coach.defaultEngine, label: "your AI coach" };
}
function coachSupported() {
  // Demo and imported games have no saved run (and so no video) on the server.
  return Boolean(state.session && /^[a-f0-9]{20}$/.test(state.session.id) && !state.session.is_temporary);
}
function currentCoachStatus() {
  return coach.status && state.session && coach.statusFor === state.session.id ? coach.status : null;
}
function coachRunning() {
  return COACH_RUNNING.has(currentCoachStatus()?.state);
}
function coachChatActive() {
  return coachSupported() && Boolean(coachEngine()) && currentCoachStatus()?.available === true;
}
function coachGameOpen() {
  return state.route?.kind === "game" && state.route.id === state.session?.id;
}
/** @returns {CoachReview | null} */
function coachReview() {
  const status = currentCoachStatus();
  if (!isRecord(status?.analysis)) return null;
  return {
    analysis: status.analysis,
    meta: isRecord(status.meta) ? status.meta : null,
    moments: coachMoments(status).map(({ id, time_s, start_s, end_s, kind, title }) =>
      ({ id, time_s, start_s, end_s, kind, title })),
  };
}
/** @param {CoachStatus | null} [status] @returns {CoachMoment[]} */
function coachMoments(status = currentCoachStatus()) {
  return /** @type {CoachMoment[]} */ (records(status?.moments).filter((moment) =>
    typeof moment.id === "string" && validTime(moment.time_s)));
}

function resetCoach() {
  coach.generation++;
  stopCoachPolling();
  coach.status = null;
  coach.statusFor = null;
  coach.error = "";
  coach.pollError = "";
  coach.actionBusy = false;
  coach.actionError = "";
  coach.cancelling = false;
  coach.editing = false;
  coach.formFor = null;
  coach.reviewKey = "";
}
function stopCoachPolling() {
  clearTimeout(coach.pollTimer ?? undefined);
  coach.pollTimer = null;
  clearInterval(coach.tickTimer ?? undefined);
  coach.tickTimer = null;
}
/** @param {number} [delay] milliseconds */
function scheduleCoachPoll(delay = COACH_POLL_MS) {
  clearTimeout(coach.pollTimer ?? undefined);
  coach.pollTimer = null;
  if (!coachRunning() || !coachGameOpen()) return;
  coach.pollTimer = setTimeout(() => {
    coach.pollTimer = null;
    if (coachRunning() && coachGameOpen()) void loadCoachStatus();
  }, delay);
}

// Re-render the coach card, and the chat only when its mode actually changes so
// polling never rebuilds buttons under the user's focus.
function updateCoach() {
  if (!state.session) return;
  renderCoach();
  if (chatModeKey() !== coach.chatMode) renderAIMode();
  applyAppLayout();
}

/** @param {unknown} status from the server, checked here @param {number} seq the request's */
function acceptCoachStatus(status, seq) {
  if (!isRecord(status) || typeof status.state !== "string" ||
      (typeof status.session_id === "string" && status.session_id !== state.session?.id)) return false;
  // A response to an older request never overwrites a newer one.
  if (seq < coach.appliedSeq) return true;
  const wasRunning = coachRunning();
  coach.appliedSeq = seq;
  coach.status = /** @type {CoachStatus} */ (status);
  coach.statusFor = /** @type {Session} */ (state.session).id;
  coach.receivedAt = performance.now();
  coach.error = "";
  coach.pollError = "";
  if (!COACH_RUNNING.has(status.state)) coach.cancelling = false;
  if (wasRunning && status.state === "completed") notice("Your AI coach review is ready.");
  updateCoach();
  scheduleCoachPoll();
  return true;
}

async function loadCoachStatus() {
  if (!coachSupported()) return;
  const id = /** @type {Session} */ (state.session).id;
  const generation = coach.generation;
  const seq = ++coach.seq;
  try {
    const status = await api(`/api/coach/${encodeURIComponent(id)}`);
    if (generation !== coach.generation) return;
    if (!acceptCoachStatus(status, seq))
      throw new Error("Vantage returned an unreadable coach status. Try again.");
  } catch (caught) {
    const error = /** @type {ApiError} */ (caught);
    if (generation !== coach.generation || seq < coach.appliedSeq) return;
    if (coachRunning() && error.status !== 404) {
      coach.pollError = "Lost touch with your coach. Reconnecting…";
      scheduleCoachPoll(4000);
    } else if (error.status === 404 || !currentCoachStatus()) {
      coach.status = null;
      coach.error = error.message || "Couldn't check your AI coach. Try again.";
    }
    updateCoach();
  }
}

async function startCoachAnalysis() {
  const engine = coachEngine();
  if (!currentCoachStatus() || !engine || coach.actionBusy || coachRunning()) return;
  const id = /** @type {Session} */ (state.session).id;
  const generation = coach.generation;
  const seq = ++coach.seq;
  const force = coach.editing;
  const player = $("ai-coach-player").value.trim();
  writeStorage(playerKey(), player);
  coach.actionBusy = true;
  coach.actionError = "";
  updateCoach();
  /** @type {{ engine: string, force: boolean, player?: string }} */
  const body = { engine: engine.id, force };
  if (player) body.player = player;
  try {
    const status = await api(`/api/coach/${encodeURIComponent(id)}/analyze`, body);
    if (generation !== coach.generation) return;
    coach.actionBusy = false;
    coach.editing = false;
    if (!acceptCoachStatus(status, seq))
      throw new Error("Vantage returned an unreadable coach status. Try again.");
    if (coachRunning()) $("ai-coach-running-title").focus({ preventScroll: true });
  } catch (error) {
    if (generation !== coach.generation) return;
    coach.actionBusy = false;
    coach.actionError = /** @type {Error} */ (error).message || "Your coach couldn’t start. Try again.";
    updateCoach();
  }
}

async function cancelCoachAnalysis() {
  if (!coachRunning() || coach.cancelling) return;
  const id = /** @type {Session} */ (state.session).id;
  const generation = coach.generation;
  const seq = ++coach.seq;
  coach.cancelling = true;
  coach.pollError = "";
  updateCoach();
  try {
    const status = await api(`/api/coach/${encodeURIComponent(id)}/cancel`, {});
    if (generation !== coach.generation) return;
    if (!acceptCoachStatus(status, seq))
      throw new Error("Vantage returned an unreadable coach status. Try again.");
    if (!$("ai-coach-start").hidden) $("ai-coach-analyze").focus({ preventScroll: true });
  } catch (error) {
    if (generation !== coach.generation) return;
    coach.cancelling = false;
    coach.pollError = /** @type {Error} */ (error).message || "Couldn’t cancel the review. Try again.";
    updateCoach();
  }
}

function coachSetupCopy() {
  return ["Install and sign in to Claude Code (", ["code", "claude"], ") or Codex (", ["code", "codex"],
    "), or set ", ["code", "ANTHROPIC_API_KEY"], ", then restart Vantage to get video feedback on this game."]
    .map((part) => typeof part === "string" ? document.createTextNode(part) : element(/** @type {"code"} */ (part[0]), "", part[1]));
}

/**
 * What the coach card says instead of its controls, if anything.
 * @param {CoachStatus | null} status @param {CoachEngine | null} engine
 * @param {boolean} running @param {boolean} hasReview
 * @returns {{ copy: string | Node[], title?: string, compact?: boolean, upload?: boolean, retry?: boolean, loading?: boolean } | null}
 */
function coachNote(status, engine, running, hasReview) {
  if (!coachSupported()) {
    // The sample's footage is synthetic: there's no video of it to upload, so it points to a game
    // of your own instead (an imported analysis can still have its video uploaded).
    if (state.session?.id === "demo") {
      return { compact: true, upload: true,
        copy: "AI video coaching reviews games you upload. Upload a match video to get feedback on your own play." };
    }
    return { compact: true, upload: true,
      copy: "AI video coaching works on saved games with video. Upload this game’s video to analyze it." };
  }
  // A running job or a saved review always shows, whatever else is unavailable.
  if (running || hasReview) return null;
  if (!coach.configured) {
    return { title: "AI coaching is unavailable",
      copy: "Couldn’t check which AI coach is available. Check that Vantage is running, then reload this page." };
  }
  if (!status && coach.error) return { title: "Your AI coach couldn’t load", copy: coach.error, retry: true };
  if (!status) return { loading: true, copy: "Checking for your AI coach…" };
  if (!engine) return { title: "Turn on AI video coaching", copy: coachSetupCopy() };
  if (status.available === false) {
    return { title: "The coach needs this game’s video", upload: true,
      copy: cleanText(status.reason) || "This game has no saved video for the coach to watch. Upload the video to analyze it." };
  }
  return null;
}

const COACH_SLOT_LABELS = ["Near left", "Near right", "Far left", "Far right"];
function replayLabelKey() {
  return `vantage.replay.you_label.${state.session?.id || ""}`;
}
/** The court position a player description starts with, else "". @param {string} value */
function matchCoachSlot(value) {
  const clean = value.trim().toLowerCase();
  return COACH_SLOT_LABELS.find((slot) => clean.startsWith(slot.toLowerCase())) || "";
}
/** @param {boolean} [syncedFromReplay] */
function syncCoachSlotChips(syncedFromReplay = false) {
  const current = $("ai-coach-player").value;
  const activeSlot = matchCoachSlot(current);
  document.querySelectorAll("[data-coach-slot]").forEach((chip) => {
    chip.setAttribute("aria-pressed", String(chip.dataset.coachSlot === activeSlot));
  });
  const note = $("ai-coach-player-sync");
  if (syncedFromReplay && activeSlot) {
    note.textContent = "Synced from 3D replay · add shirt color if players switched ends.";
    note.hidden = false;
  } else if (!activeSlot) {
    note.hidden = true;
  }
}

function renderCoach() {
  if (!state.session) return;
  const status = currentCoachStatus();
  const engine = coachEngine();
  const running = coachRunning();
  const hasReview = isRecord(status?.analysis);
  const note = coachNote(status, engine, running, hasReview);
  $("ai-coach").classList.toggle("is-compact", Boolean(note?.compact));
  $("ai-coach-note").hidden = !note;
  if (note) {
    $("ai-coach-note-title").textContent = note.title || "";
    $("ai-coach-note-title").hidden = !note.title;
    replace("ai-coach-note-copy", typeof note.copy === "string" ? [document.createTextNode(note.copy)] : note.copy);
    $("ai-coach-note").classList.toggle("is-loading", Boolean(note.loading));
    $("ai-coach-retry").hidden = !note.retry;
    $("ai-coach-upload").hidden = !note.upload;
  }

  const canAnalyze = Boolean(!note && status && engine && status.available !== false && !running);
  const failure = coach.actionError ||
    (status?.state === "failed" ? cleanText(status.error) || "Your coach couldn’t finish this review. Try again." : "");
  $("ai-coach-failure").textContent = failure;
  $("ai-coach-failure").hidden = !failure || Boolean(note) || running;

  // canAnalyze (so showStart) needs a status and an engine, and running needs a status.
  const showStart = canAnalyze && (!hasReview || coach.editing);
  $("ai-coach-start").hidden = !showStart;
  if (showStart) {
    if (coach.formFor !== state.session.id) {
      const savedCoach = readStorage(playerKey());
      const savedReplay = readStorage(replayLabelKey());
      $("ai-coach-player").value = savedCoach || savedReplay;
      coach.formFor = state.session.id;
      syncCoachSlotChips(!savedCoach && Boolean(savedReplay));
    } else {
      syncCoachSlotChips(false);
    }
    $("ai-coach-engine-field").hidden = coach.engines.length < 2;
    $("ai-coach-engine-select").value = /** @type {CoachEngine} */ (engine).id;
    $("ai-coach-start-title").textContent = coach.editing ? "Re-analyze this game" : "Get a coach’s eye on this game";
    $("ai-coach-start-copy").textContent = coach.editing
      ? "Tell your coach which player you are, or switch coaches, then run a fresh review."
      : "Your coach studies key moments from your video plus tracking data, then tells you what’s working and what to fix.";
    $("ai-coach-analyze").textContent = coach.actionBusy ? "Starting…"
      : coach.editing ? "Re-analyze" : /** @type {CoachStatus} */ (status).state === "failed" ? "Try again" : "Analyze my game";
    $("ai-coach-analyze").disabled = coach.actionBusy;
    $("ai-coach-keep").hidden = !coach.editing;
    $("ai-coach-privacy").textContent = `Sends about 12 still frames and the measurements to ${/** @type {CoachEngine} */ (engine).label}.`;
  }

  $("ai-coach-running").hidden = !running;
  if (running) {
    const stage = cleanText(/** @type {CoachStatus} */ (status).stage) || COACH_STAGES[/** @type {CoachStatus} */ (status).state];
    // Only touch the live region when the words change.
    if ($("ai-coach-stage").textContent !== stage) $("ai-coach-stage").textContent = stage;
    $("ai-coach-cancel").disabled = coach.cancelling;
    $("ai-coach-cancel").textContent = coach.cancelling ? "Cancelling…" : "Cancel";
    $("ai-coach-reconnect").textContent = coach.pollError;
    $("ai-coach-reconnect").hidden = !coach.pollError;
    renderCoachElapsed();
  }

  $("ai-coach-review").hidden = !hasReview || Boolean(note);
  if (hasReview) {
    const reanalyze = canAnalyze && !coach.editing;
    const key = JSON.stringify([state.session.id, status.analysis, status.meta, status.moments, reanalyze]);
    // Rebuild only on change: frames are served no-store and would refetch.
    if (key !== coach.reviewKey) {
      coach.reviewKey = key;
      renderCoachReview(status, reanalyze);
    }
  } else coach.reviewKey = "";

  renderGameCoachCard();
  const ticking = running && coachGameOpen();
  if (ticking && coach.tickTimer === null) coach.tickTimer = setInterval(renderCoachElapsed, 1000);
  else if (!ticking && coach.tickTimer !== null) {
    clearInterval(coach.tickTimer);
    coach.tickTimer = null;
  }
}

function renderCoachElapsed() {
  const status = currentCoachStatus();
  if (!COACH_RUNNING.has(status?.state)) return;
  const elapsed = number(/** @type {CoachStatus} */ (status).elapsed_s) + (performance.now() - coach.receivedAt) / 1000;
  $("ai-coach-elapsed").textContent = `${time(elapsed)} elapsed`;
}

function renderGameCoachCard() {
  const status = currentCoachStatus();
  const ready = coachSupported() && isRecord(status?.analysis);
  const ai = coachSupported() && Boolean(coachEngine()) && status?.available !== false;
  $("game-coach-title").textContent = ready ? "Your AI coach review is ready."
    : ai ? "Get AI feedback on this game" : "Make this game count.";
  $("game-coach-copy").textContent = ready
    ? "See what’s working, what to fix next, and which moments to rewatch."
    : ai ? "Your AI coach reviews key moments from the video and answers your questions."
      : "Review the moments behind the numbers and take a focused plan into your next session.";
}

// Seek with a short lead-in so the player sees the moment build up.
/** @param {CoachMoment} moment */
function playCoachMoment(moment) {
  const at = number(moment.time_s);
  const start = validTime(moment.start_s) ? Math.min(moment.start_s, at) : at;
  const end = validTime(moment.end_s) ? Math.max(moment.end_s, at) : at;
  reviewMoment({
    start_s: Math.max(0, start - COACH_LEAD_IN_S),
    end_s: end,
    title: moment.title || `Coach moment at ${coachTime(at)}`,
  });
}

/** @param {CoachMoment} moment @param {string} [label] */
function coachChip(moment, label = coachTime(moment.time_s)) {
  const button = element("button", "ai-chip");
  button.type = "button";
  const icon = element("span", "ai-chip-icon", "▶");
  icon.setAttribute("aria-hidden", "true");
  button.append(icon, document.createTextNode(label));
  button.setAttribute("aria-label", `Play ${moment.title || "this moment"} at ${coachTime(moment.time_s)}`);
  button.addEventListener("click", () => playCoachMoment(moment));
  return button;
}

/** @param {CoachMoment} moment */
function coachFrame(moment) {
  const frame = element("span", "ai-thumb-frame");
  const url = mediaURL(moment.frame_url);
  if (url) {
    const image = element("img");
    image.src = url;
    image.alt = `Video stills at ${coachTime(moment.time_s)}`;
    image.loading = "lazy";
    image.decoding = "async";
    image.addEventListener("error", () => image.remove(), { once: true });
    frame.append(image);
  }
  const stamp = element("span", "ai-thumb-time", coachTime(moment.time_s));
  stamp.setAttribute("aria-hidden", "true");
  frame.append(stamp);
  return frame;
}

/** @param {CoachMoment} moment */
function coachThumb(moment) {
  const button = element("button", "ai-thumb");
  button.type = "button";
  button.append(coachFrame(moment));
  button.setAttribute("aria-label", `Play ${moment.title || "this moment"} at ${coachTime(moment.time_s)}`);
  button.addEventListener("click", () => playCoachMoment(moment));
  return button;
}

// Resolve an item's cited moments and loose timestamps, dropping near-duplicates.
/**
 * @param {Record<string, unknown>} item a strength, an improvement or a chat answer
 * @param {CoachMoment[]} moments @param {string} title what a loose timestamp is called
 */
function coachReferences(item, moments, title) {
  /** @type {CoachMoment[]} */
  const cited = [];
  for (const id of Array.isArray(item.moment_ids) ? item.moment_ids : []) {
    const moment = moments.find((candidate) => candidate.id === id);
    if (moment && !cited.includes(moment)) cited.push(moment);
  }
  /** @type {CoachMoment[]} */
  const times = [];
  for (const value of Array.isArray(item.time_s) ? item.time_s : []) {
    if (validTime(value) && ![...cited.map((moment) => moment.time_s), ...times.map((entry) => entry.time_s)]
      .some((other) => Math.abs(other - value) < 0.5)) times.push({ time_s: value, title });
  }
  return { cited, times };
}

/**
 * @param {Record<string, unknown>} item @param {CoachMoment[]} moments @param {string} title
 * @param {boolean} thumbnails show the first few cited moments as stills
 */
function coachEvidence(item, moments, title, thumbnails) {
  const { cited, times } = coachReferences(item, moments, title);
  const pictured = thumbnails ? cited.filter((moment) => mediaURL(moment.frame_url)).slice(0, 3) : [];
  const chips = [...cited.filter((moment) => !pictured.includes(moment)), ...times];
  if (!pictured.length && !chips.length) return null;
  const evidence = element("div", "ai-evidence");
  pictured.forEach((moment) => evidence.append(coachThumb(moment)));
  if (chips.length) {
    const row = element("div", "ai-chips");
    chips.forEach((moment) => row.append(coachChip(moment)));
    evidence.append(row);
  }
  return evidence;
}

// High priority first; the coach's own order breaks ties.
/** @param {Record<string, unknown>} analysis */
function coachImprovements(analysis) {
  const rank = (/** @type {Record<string, unknown>} */ item) => {
    const index = PRIORITIES.indexOf(item.priority);
    return index === -1 ? 1 : index;
  };
  return records(analysis.improvements)
    .filter((item) => cleanText(item.title))
    .map((item, index) => ({ item, index }))
    .sort((a, b) => rank(a.item) - rank(b.item) || a.index - b.index)
    .map(({ item }) => item);
}

/** @param {string} title */
function reviewBlock(title) {
  const block = element("section", "ai-review-block");
  block.append(element("h3", "", title));
  return block;
}

/** @param {CoachStatus} status one with a review (renderCoach) @param {boolean} reanalyze */
function renderCoachReview(status, reanalyze) {
  const analysis = /** @type {Record<string, unknown>} */ (status.analysis);
  const moments = coachMoments(status);
  const nodes = [];
  const head = element("div", "ai-review-head");
  const headline = element("h2", "ai-review-headline", cleanText(analysis.headline) || "Your AI coach review");
  headline.id = "ai-review-headline";
  headline.tabIndex = -1;
  head.append(headline);
  if (cleanText(analysis.summary)) head.append(element("p", "ai-review-summary", analysis.summary));
  nodes.push(head);

  const players = records(analysis.players).filter((player) => cleanText(player.label) || cleanText(player.description));
  if (players.length) {
    const list = element("ul", "ai-players");
    list.setAttribute("aria-label", "Players your coach reviewed");
    players.forEach((player) => {
      const item = element("li", player.is_user === true ? "ai-player is-user" : "ai-player");
      const heading = element("div", "ai-player-head");
      if (player.side === "near" || player.side === "far") heading.append(element("span", "ai-tag", `${player.side} side`));
      heading.append(element("strong", "", cleanText(player.label) || "Player"));
      if (player.is_user === true) heading.append(element("span", "ai-tag ai-tag-you", "You"));
      item.append(heading);
      if (cleanText(player.description)) item.append(element("p", "", player.description));
      list.append(item);
    });
    nodes.push(list);
  }

  const strengths = records(analysis.strengths).filter((strength) => cleanText(strength.title));
  if (strengths.length) {
    const block = reviewBlock("What’s working");
    const list = element("ul", "ai-strengths");
    strengths.forEach((strength) => {
      const item = element("li", "ai-strength");
      const mark = element("span", "ai-check", "✓");
      mark.setAttribute("aria-hidden", "true");
      const body = element("div");
      body.append(element("strong", "", strength.title));
      if (cleanText(strength.detail)) body.append(element("p", "", strength.detail));
      const evidence = coachEvidence(strength, moments, /** @type {string} */ (strength.title), false);
      if (evidence) body.append(evidence);
      item.append(mark, body);
      list.append(item);
    });
    block.append(list);
    nodes.push(block);
  }

  const improvements = coachImprovements(analysis);
  if (improvements.length) {
    const block = reviewBlock("Work on next");
    const list = element("ol", "ai-improvements");
    improvements.forEach((item) => {
      const priority = PRIORITIES.includes(item.priority) ? /** @type {string} */ (item.priority) : "medium";
      const card = element("li", "ai-improvement");
      card.dataset.priority = priority;
      card.append(element("span", `ai-priority ai-priority-${priority}`, `${priority} priority`));
      card.append(element("h4", "", item.title));
      if (cleanText(item.observation)) card.append(element("p", "ai-observation", item.observation));
      const points = element("dl", "ai-points");
      for (const [label, value] of [["Why it matters", item.why_it_matters], ["How to fix", item.how_to_fix]]) {
        if (!cleanText(value)) continue;
        const group = element("div");
        group.append(element("dt", "", label), element("dd", "", value));
        points.append(group);
      }
      if (points.childElementCount) card.append(points);
      const drill = isRecord(item.drill) ? item.drill : {};
      if (cleanText(drill.name) || cleanText(drill.instructions)) {
        const box = element("div", "ai-drill");
        box.append(element("span", "small-label", "Drill"));
        if (cleanText(drill.name)) box.append(element("strong", "", drill.name));
        if (cleanText(drill.instructions)) box.append(element("p", "", drill.instructions));
        if (cleanText(drill.target)) box.append(element("p", "ai-drill-target", `Target: ${drill.target}`));
        card.append(box);
      }
      const evidence = coachEvidence(item, moments, /** @type {string} */ (item.title), true);
      if (evidence) card.append(evidence);
      list.append(card);
    });
    block.append(list);
    nodes.push(block);
  }

  if (moments.length) {
    const notes = new Map(records(analysis.moment_notes)
      .filter((note) => typeof note.moment_id === "string" && cleanText(note.note))
      .map((note) => [note.moment_id, note.note]));
    const block = reviewBlock("Key moments");
    block.append(element("p", "ai-review-hint", "Stills your coach studied. Select one to play it in the video."));
    const list = element("ul", "ai-moments");
    moments.forEach((moment) => {
      const item = element("li");
      const button = element("button", "ai-moment");
      button.type = "button";
      const copy = element("span", "ai-moment-copy");
      const kind = MOMENT_KINDS[/** @type {string} */ (moment.kind)];
      copy.append(element("span", "ai-moment-meta", kind ? `${coachTime(moment.time_s)} · ${kind}` : coachTime(moment.time_s)));
      copy.append(element("strong", "", cleanText(moment.title) || "Key moment"));
      if (notes.has(moment.id)) copy.append(element("span", "ai-moment-note", notes.get(moment.id)));
      button.append(coachFrame(moment), copy);
      button.addEventListener("click", () => playCoachMoment(moment));
      item.append(button);
      list.append(item);
    });
    block.append(list);
    nodes.push(block);
  }

  if (cleanText(analysis.next_focus)) {
    const focus = element("div", "ai-focus");
    focus.append(element("span", "small-label", "Next session focus"), element("p", "", analysis.next_focus));
    nodes.push(focus);
  }
  if (cleanText(analysis.limitations)) nodes.push(element("p", "ai-limitations", analysis.limitations));

  const meta = isRecord(status.meta) ? status.meta : {};
  const footer = element("div", "ai-review-footer");
  footer.append(element("span", "", [
    `Reviewed by ${cleanText(meta.engine_label) || "your AI coach"}`,
    cleanText(meta.model), relativeTime(meta.created_at),
  ].filter(Boolean).join(" · ")));
  if (reanalyze) {
    const button = element("button", "button button-secondary button-small", "Re-analyze");
    button.type = "button";
    button.addEventListener("click", () => {
      coach.editing = true;
      coach.actionError = "";
      updateCoach();
      $("ai-coach-player").focus();
    });
    footer.append(button);
  }
  nodes.push(footer);
  replace("ai-coach-review", nodes);
}

/** The review as plain text, for the exported report. @param {CoachReview} review */
function coachReviewLines(review) {
  const { analysis, meta, moments } = review;
  const lines = ["", "AI COACH REVIEW"];
  const reviewer = [cleanText(meta?.engine_label), cleanText(meta?.model)].filter(Boolean).join(" · ");
  const created = new Date(/** @type {string} */ (meta?.created_at));
  const date = Number.isFinite(created.getTime())
    ? new Intl.DateTimeFormat(undefined, { month: "short", day: "numeric", year: "numeric" }).format(created) : "";
  lines.push(`Reviewed by ${reviewer || "AI coach"}${date ? ` on ${date}` : ""} · from sampled video stills and tracking estimates`);
  for (const value of [analysis.headline, analysis.summary]) if (cleanText(value)) lines.push(cleanText(value));
  const times = (/** @type {Record<string, unknown>} */ item) => {
    const { cited, times: loose } = coachReferences(item, moments, "");
    const all = [...cited, ...loose].map((entry) => entry.time_s).sort((a, b) => a - b).map(coachTime);
    return all.length ? all.join(", ") : "";
  };
  const players = records(analysis.players).filter((player) => cleanText(player.label));
  if (players.length) {
    lines.push("", "Players: " + players.map((player) =>
      `${player.side === "near" || player.side === "far" ? `${player.side} side · ` : ""}${cleanText(player.label)}${player.is_user === true ? " (you)" : ""}`,
    ).join("; "));
  }
  const strengths = records(analysis.strengths).filter((strength) => cleanText(strength.title));
  if (strengths.length) {
    lines.push("", "What's working");
    strengths.forEach((strength) => {
      const at = times(strength);
      lines.push(`- ${cleanText(strength.title)}${cleanText(strength.detail) ? `: ${cleanText(strength.detail)}` : ""}${at ? ` (${at})` : ""}`);
    });
  }
  const improvements = coachImprovements(analysis);
  if (improvements.length) {
    lines.push("", "Work on next");
    improvements.forEach((item, index) => {
      const priority = PRIORITIES.includes(item.priority) ? /** @type {string} */ (item.priority).toUpperCase() : "MEDIUM";
      lines.push(`${index + 1}. [${priority}] ${cleanText(item.title)}`);
      if (cleanText(item.observation)) lines.push(`   ${cleanText(item.observation)}`);
      if (cleanText(item.why_it_matters)) lines.push(`   Why it matters: ${cleanText(item.why_it_matters)}`);
      if (cleanText(item.how_to_fix)) lines.push(`   How to fix: ${cleanText(item.how_to_fix)}`);
      const drill = isRecord(item.drill) ? item.drill : {};
      if (cleanText(drill.name) || cleanText(drill.instructions)) {
        lines.push(`   Drill: ${[cleanText(drill.name), cleanText(drill.instructions)].filter(Boolean).join(" — ")}`);
      }
      if (cleanText(drill.target)) lines.push(`   Target: ${cleanText(drill.target)}`);
      const at = times(item);
      if (at) lines.push(`   Review at: ${at}`);
    });
  }
  if (cleanText(analysis.next_focus)) lines.push("", `Next session focus: ${cleanText(analysis.next_focus)}`);
  if (cleanText(analysis.limitations)) lines.push(`Limitations: ${cleanText(analysis.limitations)}`);
  return lines;
}

// Chat in AI mode: the answer may cite moments, loose times, and frames the
// server extracted for this question.
/** The paused or playing video's time, in tenths of a second, if a coach can ask about it. @returns {number | null} */
function currentVideoMoment() {
  const video = $("session-video");
  if (!state.hasVideo || video.readyState < 1) return null;
  const at = Math.round(video.currentTime * 10) / 10;
  const duration = state.session?.stats?.video?.duration_s;
  if (!Number.isFinite(at) || at <= 0 || (validTime(duration) && at > duration)) return null;
  return at;
}

function renderMomentControls() {
  if (!coachChatActive()) return;
  const at = currentVideoMoment();
  const label = at === null ? "" : `· ${coachTime(at)}`;
  if ($("coach-moment-time").textContent !== label) $("coach-moment-time").textContent = label;
  $("coach-ask-moment").disabled = state.chatBusy || at === null;
  $("coach-ask-moment").textContent = at === null
    ? "Play video to ask about a moment"
    : `Ask about ${coachTime(at)}`;
}

/**
 * @param {Record<string, unknown>} result POST /api/coach/<id>/chat (video_coach.py's chat)
 * @param {CoachEngine | null} engine @returns {ChatResult}
 */
function coachChatResult(result, engine) {
  const moments = coachMoments();
  const frames = records(result.frames)
    .filter((frame) => validTime(frame.time_s) && mediaURL(frame.frame_url))
    .slice(0, 4)
    .map((frame) => /** @type {CoachMoment} time_s and frame_url checked above */ ({
      id: cleanText(frame.id), time_s: frame.time_s, frame_url: frame.frame_url,
      title: `Frames around ${coachTime(frame.time_s)}`,
    }));
  const known = [...moments, ...frames.filter((frame) => frame.id)];
  const { cited, times } = coachReferences(result, known, "Moment your coach mentioned");
  const chips = [...cited, ...times]
    .filter((moment) => !frames.some((frame) => Math.abs(frame.time_s - moment.time_s) < 0.5))
    .map(({ time_s, start_s, end_s, title }) => ({ time_s, start_s, end_s, title }))
    .sort((a, b) => a.time_s - b.time_s);
  return {
    source: "ai-coach",
    engine_label: cleanText(result.engine_label) || engine?.label || "AI",
    chips,
    frames,
    follow_ups: (Array.isArray(result.follow_ups) ? result.follow_ups : [])
      .map(cleanText).filter(Boolean).slice(0, 3),
  };
}

/** @param {HTMLElement} message @param {string} role @param {ChatResult} result */
function appendCoachExtras(message, role, result) {
  if (role === "user") {
    if (validTime(result.at_s)) {
      const row = element("div", "ai-chips");
      row.append(coachChip({ time_s: result.at_s, title: "The moment you asked about" }, `Asked at ${coachTime(result.at_s)}`));
      message.append(row);
    }
    return;
  }
  if (result.frames?.length) {
    const frames = element("div", "ai-frames");
    result.frames.forEach((frame) => frames.append(coachThumb(frame)));
    message.append(frames);
  }
  if (result.chips?.length) {
    const row = element("div", "ai-chips");
    result.chips.forEach((moment) => row.append(coachChip(moment)));
    message.append(row);
  }
  if (result.follow_ups?.length) {
    // Only the latest answer offers follow-ups.
    $("chat-log").querySelectorAll(".ai-follow-ups").forEach((/** @type {Element} */ node) => node.remove());
    const group = element("div", "ai-follow-ups");
    group.setAttribute("role", "group");
    group.setAttribute("aria-label", "Suggested follow-up questions");
    result.follow_ups.forEach((question) => {
      const button = element("button", "ai-follow-up", question);
      button.type = "button";
      button.disabled = state.chatBusy;
      button.addEventListener("click", () => {
        $("chat-input").value = question;
        submitQuestion(question);
      });
      group.append(button);
    });
    message.append(group);
  }
}

function coachPendingMessage() {
  const node = element("div", "pending-message ai-pending");
  const ring = element("span", "loading-ring");
  ring.setAttribute("aria-hidden", "true");
  const clock = element("span", "ai-pending-time", "0s");
  // The ticking clock stays out of the chat's live region.
  clock.setAttribute("aria-hidden", "true");
  node.append(ring, element("span", "", "Coach is watching the video…"), clock);
  const started = Date.now();
  const timer = setInterval(() => {
    if (!node.isConnected) clearInterval(timer);
    else clock.textContent = `${Math.floor((Date.now() - started) / 1000)}s`;
  }, 1000);
  return { node, stop: () => clearInterval(timer) };
}

/** @param {string} raw @param {{ moment?: boolean }} [options] moment: ask about the paused video */
async function submitCoachQuestion(raw, { moment = false } = {}) {
  const question = raw.trim();
  if (!question || !state.session || state.chatBusy) return;
  if (question.length > 2000) {
    $("chat-error").textContent = "Keep your question under 2,000 characters.";
    $("chat-error").hidden = false;
    return;
  }
  const atS = moment || $("coach-include-moment").checked ? currentVideoMoment() : null;
  if (moment && atS === null) {
    notice("Play or pause the video at the moment you want feedback on.");
    return;
  }
  const sessionId = state.session.id;
  const engine = coachEngine();
  const generation = state.generation;
  const chatGeneration = ++state.chatGeneration;
  const stale = () => generation !== state.generation || chatGeneration !== state.chatGeneration;
  state.chatBusy = true;
  $("chat-error").hidden = true;
  $("chat-input").value = "";
  $("chat-input").disabled = true;
  $("send-button").disabled = true;
  renderSuggestions();
  const userMessage = addMessage("user", question, atS === null ? undefined : { source: "ai-coach", at_s: atS });
  const pending = coachPendingMessage();
  $("chat-log").append(pending.node);
  $("chat-log").scrollTop = $("chat-log").scrollHeight;
  /** @type {{ message: string, history: ChatTurn[], engine?: string, player?: string, at_s?: number }} */
  const body = {
    message: question,
    history: state.history.slice(-12).map((item) => ({
      role: item.role,
      content: item.content.slice(0, 2000),
    })),
  };
  if (engine) body.engine = engine.id;
  const player = readStorage(playerKey()).trim();
  if (player) body.player = player;
  if (atS !== null) body.at_s = atS;
  try {
    const result = await api(`/api/coach/${encodeURIComponent(sessionId)}/chat`, body, { timeoutMs: 210_000 });
    if (stale()) return;
    const answer = cleanText(result?.answer);
    if (!answer) throw new Error("The coach returned an empty response. Try again.");
    pending.node.remove();
    addMessage("assistant", answer, coachChatResult(result, engine));
    state.history.push(
      { role: "user", content: question },
      { role: "assistant", content: answer },
    );
    state.history = state.history.slice(-12);
  } catch (error) {
    if (stale()) return;
    pending.node.remove();
    userMessage.remove();
    state.chatEntries.pop();
    $("chat-input").value = question;
    $("chat-error").textContent =
      /** @type {Error} */ (error).message || "Your coach couldn’t answer. Please try again.";
    $("chat-error").hidden = false;
  } finally {
    pending.stop();
    if (!stale()) {
      state.chatBusy = false;
      $("chat-input").disabled = false;
      $("send-button").disabled = false;
      renderSuggestions();
      $("chat-input").focus({ preventScroll: true });
    }
  }
}

$("import-button").addEventListener("click", () => $("stats-file").click());
// Every analysis writes stats.json, so the file's name says nothing about the game: use the
// name the analysis recorded, else its original video's name, before the file's.
/**
 * @param {any} stats the file's JSON as it is, before the server checks it: each field read here
 *   is checked first
 * @param {File} file
 */
function importedGameName(stats, file) {
  const recorded =
    typeof stats?.session_name === "string" ? stats.session_name.trim() : "";
  if (recorded) return recorded.slice(0, 200);
  const input = [stats?.original_input, stats?.input].find(
    (value) => typeof value === "string" && value,
  );
  const video = (input || "").split(/[\\/]/).pop().replace(/\.[^.]+$/, "");
  if (video && !["source", "prepared", "annotated"].includes(video.toLowerCase()))
    return video.slice(0, 200);
  const fileName = file.name.replace(/\.json$/i, "");
  return fileName && fileName.toLowerCase() !== "stats"
    ? fileName.slice(0, 200)
    : "Imported game";
}
$("stats-file").addEventListener("change", async (/** @type {FileChoiceEvent} */ event) => {
  const file = event.target.files[0];
  event.target.value = "";
  if (!file) return;
  showError("");
  try {
    if (file.size > 2_000_000) throw new Error("Import a stats.json file smaller than 2 MB.");
    let stats;
    try { stats = JSON.parse(await file.text()); }
    catch { throw new Error("This file isn't valid JSON. Choose stats.json from a completed Vantage analysis."); }
    const session = await api("/api/session", { stats,
      name: importedGameName(stats, file) });
    session.is_temporary = true;
    state.temporarySessions.set(session.id, session);
    renderLibrary();
    await navigate(gamePath(session.id));
    notice("Analysis imported. This game is available until you reload the page.");
  } catch (error) { showError(/** @type {Error} */ (error).message || "Could not import this analysis."); }
});
document.addEventListener("click", (event) => {
  const link = /** @type {HTMLAnchorElement | null} */ (/** @type {Element} */ (event.target).closest("a[data-route]"));
  if (!link || event.defaultPrevented || event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
  const url = new URL(link.href, window.location.href);
  if (url.origin !== window.location.origin) return;
  event.preventDefault();
  void navigate(url.pathname);
});
window.addEventListener("popstate", () => { void applyRoute(); });
// On desktop the guidance column stays beside the game, 24 px below the top of the window. One taller
// than the window is pinned by its bottom, 24 px above the window's bottom: the page scrolls to its
// last card, and when it grows (a coach reply) it grows upward, so the reply stays in view.
const GUIDANCE_PIN_MARGIN = 24;
function fitGuidanceColumn() {
  const column = /** @type {HTMLElement} */ (document.querySelector(".coach-column"));
  // In a window 500 px tall or less the tabs are pinned at the top too: start below them.
  const above = SHORT_SCREEN.matches ? $("game-tabs").offsetHeight : 0;
  const top = Math.min(GUIDANCE_PIN_MARGIN + above, window.innerHeight - column.offsetHeight - GUIDANCE_PIN_MARGIN);
  column.style.setProperty("--guidance-top", `${top}px`);
}
new ResizeObserver(fitGuidanceColumn).observe(/** @type {HTMLElement} */ (document.querySelector(".coach-column")));
window.addEventListener("resize", fitGuidanceColumn);
$("coaching-retry").addEventListener("click", () => { void loadReport(); });
document
  .querySelectorAll("[data-focus]")
  .forEach((button) =>
    button.addEventListener("click", () => setFocus(/** @type {string} */ (button.dataset.focus))),
  );
$("export-button").addEventListener("click", exportReport);
$("chat-form").addEventListener("submit", (/** @type {SubmitEvent} */ event) => {
  event.preventDefault();
  submitQuestion($("chat-input").value);
});
$("chat-input").addEventListener("keydown", (/** @type {KeyboardEvent & { target: HTMLTextAreaElement }} */ event) => {
  if (event.key === "Enter" && !event.shiftKey && !event.isComposing) {
    event.preventDefault();
    submitQuestion(event.target.value);
  }
});
$("use-ai").addEventListener("change", renderAIMode);
$("coach-ask-moment").addEventListener("click", () => {
  submitQuestion("What should I improve in this moment?", { moment: true });
});
$("ai-coach-start").addEventListener("submit", (/** @type {SubmitEvent} */ event) => {
  event.preventDefault();
  void startCoachAnalysis();
});
$("ai-coach-player").addEventListener("input", (/** @type {Event & { target: HTMLInputElement }} */ event) => {
  if (!state.session) return;
  const val = event.target.value.trim();
  writeStorage(playerKey(), val);
  const slot = matchCoachSlot(val);
  if (slot) writeStorage(replayLabelKey(), slot);
  syncCoachSlotChips(false);
});
document.querySelectorAll("[data-coach-slot]").forEach((chip) => {
  chip.addEventListener("click", () => {
    if (!state.session) return;
    const slot = /** @type {string} */ (chip.dataset.coachSlot);
    const raw = $("ai-coach-player").value.trim();
    const prev = matchCoachSlot(raw);
    const rest = prev ? raw.slice(prev.length).replace(/^[,\s·-]+/, "").trim() : raw;
    const next = prev === slot ? rest : (rest ? `${slot}, ${rest}` : slot);
    $("ai-coach-player").value = next;
    writeStorage(playerKey(), next);
    if (prev === slot) writeStorage(replayLabelKey(), "");
    else writeStorage(replayLabelKey(), slot);
    const match = globalThis.VantageReplay?.players?.().find(
      (p) => p.label.toLowerCase() === slot.toLowerCase(),
    );
    if (match) globalThis.VantageReplay?.choose?.(prev === slot ? null : match.id);
    syncCoachSlotChips(false);
    $("ai-coach-player").focus({ preventScroll: true });
  });
});
window.addEventListener("vantage:player-chosen", (event) => {
  if (!state.session || event.detail?.sessionId !== state.session.id) return;
  if (!readStorage(playerKey()) && event.detail.label) {
    $("ai-coach-player").value = event.detail.label;
    syncCoachSlotChips(true);
  }
});
$("ai-coach-engine-select").addEventListener("change", (/** @type {Event & { target: HTMLSelectElement }} */ event) => {
  writeStorage(COACH_ENGINE_KEY, event.target.value);
  updateCoach();
});
$("ai-coach-keep").addEventListener("click", () => {
  coach.editing = false;
  coach.actionError = "";
  updateCoach();
  $("ai-review-headline")?.focus({ preventScroll: true });
});
$("ai-coach-cancel").addEventListener("click", () => { void cancelCoachAnalysis(); });
$("ai-coach-retry").addEventListener("click", () => {
  coach.error = "";
  updateCoach();
  void loadCoachStatus();
});
$("ai-coach-upload").addEventListener("click", () => openAnalysisPanel());
for (const type of ["loadedmetadata", "timeupdate", "seeked", "emptied"]) {
  $("session-video").addEventListener(type, renderMomentControls);
}
$("rename-button").addEventListener("click", startRename);
$("rename-cancel").addEventListener("click", stopRename);
$("rename-form").addEventListener("submit", (/** @type {SubmitEvent} */ event) => { void saveRename(event); });
$("rename-input").addEventListener("keydown", (/** @type {KeyboardEvent} */ event) => {
  if (event.key === "Escape") {
    event.preventDefault();
    stopRename();
  }
});
$("delete-button").addEventListener("click", () => { void deleteGame(); });
$("video-button").addEventListener("click", () => $("video-file").click());
$("video-attach-trigger").addEventListener("click", () => {
  if (state.session?.id === "demo") void navigate(gamePath("demo", "replay"));
  else $("video-file").click();
});
// The whole card answers a tap, not just its 64 px button: people tap the words under it and
// the court around it. The button stays the control for keyboards and screen readers.
$("video-empty").addEventListener("click", (/** @type {MouseEvent & { target: Element }} */ event) => {
  if (!event.target.closest("button, a, input")) $("video-attach-trigger").click();
});
$("video-file").addEventListener("change", (/** @type {FileChoiceEvent} */ event) => {
  const file = event.target.files[0];
  event.target.value = "";
  if (!file) return;
  if (
    !file.type.startsWith("video/") &&
    !/\.(mp4|mov|m4v|webm|ogg)$/i.test(file.name)
  ) {
    notice("Choose a video file, such as MP4, MOV, or WebM.");
    return;
  }
  state.videoFile = file;
  setVideo(URL.createObjectURL(file), true);
});
$("session-video").addEventListener("loadedmetadata", () => {
  // With no game to resume and none open, both sides were undefined, so this compared equal and threw.
  if (state.pendingResume && state.pendingResume.id === state.session?.id) {
    const video = $("session-video");
    if (state.pendingResume.time < video.duration) video.currentTime = state.pendingResume.time;
    state.pendingResume = null;
  }
  if (state.pendingSeek) seekVideo(state.pendingSeek);
  else
    $("video-status").textContent = state.videoURL
      ? "Local video · match it to this analysis for accurate timestamps."
      : "Session video · timestamps match the analyzed recording.";
});
$("session-video").addEventListener("loadstart", () => {
  if (state.hasVideo)
    $("video-status").textContent = "Preparing video for playback…";
});
$("session-video").addEventListener("error", () => {
  if (!state.hasVideo) return;
  state.videoFailed = true;
  syncVideoButton();
  $("video-status").textContent =
    "This video couldn't be played. Choose Change video to attach the recording you analyzed.";
});
window.addEventListener("beforeunload", () => {
  if (state.videoURL) URL.revokeObjectURL(state.videoURL);
});

/** @type {HTMLElement} */ (document
  .querySelector('.quality-card a[href="#evidence-title"]'))
  .addEventListener("click", () => {
    $("evidence-title").closest("details").open = true;
  });

// Video analysis is independent from the session being reviewed. The local server
// owns jobs; this client keeps only the current job ID so reloads can reconnect.
const ANALYSIS_STORAGE_KEY = "vantage.analysis.job.v1";
const CORNER_NAMES = ["near-left", "near-right", "far-right", "far-left"];
const TERMINAL_ANALYSIS_STATES = new Set(["completed", "failed", "cancelled"]);
/**
 * @typedef {object} AnalysisState the video being uploaded and analyzed
 * @property {boolean} available
 * @property {boolean} configLoaded
 * @property {string} configError
 * @property {number} maxBytes
 * @property {number} maxDuration seconds
 * @property {AnalysisJob | null} job
 * @property {boolean} uploading
 * @property {string} uploadName
 * @property {number | null} uploadProgress
 * @property {XMLHttpRequest | null} xhr the upload's request
 * @property {number} generation
 * @property {number | null} pollTimer
 * @property {number | null} pollingGeneration
 * @property {boolean} actionBusy
 * @property {boolean} cancelling
 * @property {(number[] | null)[]} corners the court's four outer corners as marked, in video pixels
 * @property {string | null} previewId the job the preview frame belongs to
 * @property {boolean} previewReady
 * @property {string} error
 * @property {boolean} connectionError
 * @property {boolean} dismissed
 * @property {boolean} openingResult
 */
/** @type {AnalysisState} */
const analysis = {
  available: false,
  configLoaded: false,
  configError: "Checking the local analyzer…",
  maxBytes: 4294967296,
  maxDuration: 1200,
  job: null,
  uploading: false,
  uploadName: "",
  uploadProgress: null,
  xhr: null,
  generation: 0,
  pollTimer: null,
  pollingGeneration: null,
  actionBusy: false,
  cancelling: false,
  corners: [null, null, null, null],
  previewId: null,
  previewReady: false,
  error: "",
  connectionError: false,
  dismissed: false,
  openingResult: false,
};

/** @param {string | null} id */
function rememberAnalysisJob(id) {
  try {
    if (id) localStorage.setItem(ANALYSIS_STORAGE_KEY, id);
    else localStorage.removeItem(ANALYSIS_STORAGE_KEY);
  } catch {
    /* Jobs still run if browser storage is unavailable. */
  }
}
/** @param {AnalysisJob | null} [job] */
function analysisTerminal(job = analysis.job) {
  return Boolean(job && TERMINAL_ANALYSIS_STATES.has(job.status));
}
function invalidateAnalysisRequests() {
  analysis.generation++;
  analysis.pollingGeneration = null;
  clearTimeout(analysis.pollTimer ?? undefined);
}
/** "4 GB" or "512 MB", as the server's size_label shows the upload limit. @param {number} bytes */
function sizeLabel(bytes) {
  const gib = bytes / 1024 ** 3;
  return gib >= 1 ? `${Number(gib.toFixed(1))} GB` : `${Math.floor(bytes / 1024 ** 2)} MB`;
}
/**
 * @param {{ analysis_available: boolean, max_upload_bytes: number, max_duration_s: number, analysis_error?: string }} config
 *   GET /api/config (coaching_jobs.py's config, with the coach's and AI chat's)
 */
function configureAnalysis(config) {
  analysis.configLoaded = true;
  analysis.available = Boolean(config.analysis_available);
  analysis.maxBytes = Number.isFinite(config.max_upload_bytes)
    ? config.max_upload_bytes
    : 4294967296;
  analysis.maxDuration = Number.isFinite(config.max_duration_s)
    ? config.max_duration_s
    : 1200;
  analysis.configError = analysis.available
    ? ""
    : config.analysis_error ||
      "Video analysis is unavailable. Restart the local app with the trained detector installed.";
  $("analysis-file-limits").textContent =
    `MP4, MOV, M4V, WebM or AVI · up to ${sizeLabel(analysis.maxBytes)} · ${Math.round(analysis.maxDuration / 60)} minutes`;
  renderAnalysis();
}
// A video that failed while uploading or preparing never reached analysis: say so, and keep the
// steps on Upload, rather than "Analysis could not finish" on step 3.
/** @param {AnalysisJob | null} [job] */
function failedBeforeAnalysis(job = analysis.job) {
  return (
    job?.status === "failed" &&
    ["Upload failed", "Preparation failed"].includes(job.stage)
  );
}
/** @param {AnalysisJob | null} [job] */
function analysisStageLabel(job = analysis.job) {
  if (analysis.uploading) return "Uploading video";
  if (analysis.cancelling) return "Cancelling analysis…";
  const labels = {
    preparing: "Preparing your video",
    awaiting_calibration: "Ready to mark the court",
    queued: "Waiting for the analyzer",
    analyzing: "Analyzing your game",
    rendering: "Creating your annotated replay",
    // The analysis measured the game; an AI coach review only exists once you ask for one on
    // the game's Coaching tab ("Your AI coach review is ready."), so this doesn't promise one.
    completed: "Game analysis ready",
    failed: failedBeforeAnalysis(job)
      ? "This video can't be used"
      : "Analysis could not finish",
    cancelled: "Analysis cancelled",
  };
  return labels[/** @type {keyof typeof labels} */ (job?.status)] || "Video analysis";
}
function renderAnalysis() {
  const job = analysis.job;
  const terminal = analysisTerminal();
  const calibrating = job?.status === "awaiting_calibration";
  const processing =
    analysis.uploading || Boolean(job && !terminal && !calibrating);
  $("analysis-upload-panel").hidden = Boolean(job) || analysis.uploading;
  $("analysis-progress-panel").hidden = !processing;
  $("analysis-calibration-panel").hidden = !calibrating;
  $("analysis-result-panel").hidden = !terminal;
  $("analysis-choose-file").disabled =
    !analysis.available || analysis.uploading;
  $("analysis-file").disabled = !analysis.available || analysis.uploading;
  const error =
    analysis.error || (!job && !analysis.uploading ? analysis.configError : "");
  $("analysis-error").textContent = error;
  $("analysis-error").hidden = !error;
  $("analysis-retry").hidden = !analysis.connectionError;
  $("analysis-retry").disabled = analysis.actionBusy;
  const activeStep =
    analysis.uploading ||
    !job ||
    job.status === "preparing" ||
    failedBeforeAnalysis(job)
      ? "upload"
      : calibrating
        ? "court"
        : "results";
  document.querySelectorAll("[data-analysis-step]").forEach((node) => {
    node.toggleAttribute(
      "data-active",
      node.dataset.analysisStep === activeStep,
    );
    if (node.dataset.analysisStep === activeStep)
      node.setAttribute("aria-current", "step");
    else node.removeAttribute("aria-current");
  });
  $("analysis-job-stage").textContent = analysisStageLabel();
  $("analysis-job-name").textContent = analysis.uploading
    ? analysis.uploadName
    : job?.name || "";
  let progress = analysis.uploading ? analysis.uploadProgress : job?.progress;
  if (typeof progress === "number" && Number.isFinite(progress)) {
    progress = Math.max(0, Math.min(1, progress));
    $("analysis-progress").value = progress;
    $("analysis-job-percent").textContent = percent(progress);
  } else {
    $("analysis-progress").removeAttribute("value");
    $("analysis-job-percent").textContent = "";
  }
  // With no job, `undefined > 0` is false, so the counts are only read from a job.
  const frames =
    /** @type {number} */ (job?.total_frames) > 0
      ? `${Number(/** @type {AnalysisJob} */ (job).frames_done || 0).toLocaleString()} / ${Number(/** @type {AnalysisJob} */ (job).total_frames).toLocaleString()} frames`
      : "";
  const timeLeft = analysis.uploading ? "" : analysisTimeLeft(job);
  $("analysis-job-detail").textContent = analysis.uploading
    ? "Keep this tab open until the upload finishes."
    : [job?.stage, frames, timeLeft].filter(Boolean).join(" · ");
  // Once the game is in the library (its video being prepared) it can't be cancelled.
  $("analysis-cancel").hidden =
    !analysis.uploading && (!job || terminal || job.cancellable === false);
  $("analysis-cancel").textContent = analysis.uploading
    ? "Cancel upload"
    : "Cancel analysis";
  $("analysis-cancel").disabled = analysis.actionBusy || analysis.cancelling;
  $("analysis-background-note").textContent = analysis.uploading
    ? "Your video is being copied to the local analyzer. Keep this tab open."
    : job && !terminal
      ? "You can hide this panel. Processing continues while the local app is running."
      : "Processing stays on this computer. No AI account is needed to analyze a video.";
  // analysisTerminal() needs a job.
  if (terminal) {
    $("analysis-result-title").textContent = analysisStageLabel();
    $("analysis-result-copy").textContent =
      /** @type {AnalysisJob} */ (job).status === "completed"
        ? "Open the annotated replay, review the measured evidence, and choose your next practice focus."
        : /** @type {AnalysisJob} */ (job).status === "failed"
          ? /** @type {AnalysisJob} */ (job).error ||
            "Try a shorter, fixed-camera recording with a clearly visible court."
          : "This job has stopped. You can choose another video when you’re ready.";
  }
  $("analysis-view-results").hidden = job?.status !== "completed";
  $("analysis-view-results").disabled = analysis.openingResult;
  $("analysis-another").disabled = analysis.openingResult;
  // The panel already shows the job, so the banner behind it stays hidden while it's open (it
  // read "Ready to mark the court · Mark court" through the scrim beside the frame you mark).
  $("analysis-banner").hidden =
    analysis.dismissed || (!job && !analysis.uploading) || $("analysis-dialog").open;
  $("analysis-banner-dismiss").hidden = !terminal;
  $("analysis-banner-title").textContent = analysisStageLabel();
  $("analysis-banner-copy").textContent = analysis.uploading
    ? analysis.uploadName
    : [job?.name, timeLeft].filter(Boolean).join(" · ");
  $("analysis-banner-open").textContent =
    job?.status === "completed"
      ? "View results"
      : calibrating
        ? "Mark court"
        : terminal
          ? "Review status"
          : "View progress";
  renderCalibration();
}
function resetAnalysis() {
  invalidateAnalysisRequests();
  analysis.job = null;
  analysis.uploading = false;
  analysis.uploadProgress = null;
  analysis.error = "";
  analysis.connectionError = false;
  analysis.actionBusy = false;
  analysis.cancelling = false;
  analysis.dismissed = false;
  analysis.previewId = null;
  analysis.previewReady = false;
  analysis.corners = [null, null, null, null];
  $("analysis-synthetic").checked = false;
  rememberAnalysisJob(null);
  renderAnalysis();
}
function openAnalysisPanel() {
  if (analysis.dismissed && analysisTerminal()) resetAnalysis();
  if (!$("analysis-dialog").open) $("analysis-dialog").showModal();
  renderAnalysis();
}
/** @param {AnalysisJob} job the server's, checked first @param {boolean} [autoOpen] */
function acceptAnalysisJob(job, autoOpen = true) {
  if (!job || typeof job.id !== "string" || typeof job.status !== "string")
    throw new Error(
      "The analyzer returned an unreadable job. Please reconnect.",
    );
  const justCompleted =
    job.status === "completed" &&
    !(analysis.job?.id === job.id && analysis.job.status === "completed");
  analysis.job = job;
  analysis.error = "";
  analysis.connectionError = false;
  if (analysisTerminal(job)) analysis.cancelling = false;
  // Remember only an analysis that's still going, so a reload can reconnect to it. A finished one
  // is in the library; remembering it meant that after Vantage restarted (the jobs live in its
  // memory), the next upload opened on a red "no longer available" error about it.
  rememberAnalysisJob(analysisTerminal(job) ? null : job.id);
  if (job.status === "awaiting_calibration" && analysis.previewId !== job.id) {
    analysis.previewId = job.id;
    analysis.previewReady = false;
    analysis.corners = [null, null, null, null];
    const margin = cornerMargin(job.video);
    for (let index = 0; index < 4; index++) {
      $("corner-" + index + "-x").value = "";
      $("corner-" + index + "-y").value = "";
      for (const axis of ["x", "y"]) $("corner-" + index + "-" + axis).min = String(-margin);
      $("corner-" + index + "-x").max = String(job.video.width - 1 + margin);
      $("corner-" + index + "-y").max = String(job.video.height - 1 + margin);
    }
    const maxTime = Math.max(0, Math.floor((job.video.duration_s || 0) * 2) / 2);
    $("calibration-frame-time").max = String(maxTime || 1);
    $("calibration-frame-time").value = "0";
    $("calibration-frame-time").disabled = maxTime <= 0;
    $("calibration-frame-label").textContent = "0:00";
    // The frame is the video inside its border (cornerMargin), the image inset by that much.
    const frame = $("calibration-frame");
    const framed = [job.video.width + 2 * margin, job.video.height + 2 * margin];
    frame.style.aspectRatio = `${framed[0]} / ${framed[1]}`;
    frame.style.setProperty("--inset-x", `${(margin / framed[0]) * 100}%`);
    frame.style.setProperty("--inset-y", `${(margin / framed[1]) * 100}%`);
    $("analysis-preview").src =
      `/api/analysis/${encodeURIComponent(job.id)}/preview`;
  }
  renderAnalysis();
  if (job.status === "completed" && autoOpen && $("analysis-dialog").open) {
    void openCompletedAnalysis();
  } else if (!analysisTerminal(job) && job.status !== "awaiting_calibration") {
    scheduleAnalysisPoll();
  } else if (justCompleted) {
    // Finished with the panel hidden: put the new game in Your games now, not after a reload.
    void refreshLibrary();
  }
}
// Time left, from how fast the current step has gone over the last 20 seconds of progress.
// Detecting is the last long step: the statistics after it take seconds, and the game page draws
// the overlays over the video itself rather than waiting for them to be rendered into a copy.
/** @type {{ key: string, samples: [number, number][] }} samples: when, and frames done then */
const analysisPace = { key: "", samples: [] };
// Only a job has a stage, so `job` is set wherever a stage is measured.
/** @param {AnalysisJob | null} job */
function analysisTimeLeft(job) {
  const stage = job?.stage || "";
  const measured = /^(detect|render)/i.test(stage) && /** @type {AnalysisJob} */ (job).total_frames > 0;
  const key = measured ? `${/** @type {AnalysisJob} */ (job).id}:${stage}` : "";
  if (key !== analysisPace.key) {
    analysisPace.key = key;
    analysisPace.samples = [];
  }
  if (!measured) return "";
  const now = performance.now();
  const samples = analysisPace.samples;
  const done = Number(/** @type {AnalysisJob} */ (job).frames_done) || 0;
  if (!samples.length || samples[samples.length - 1][1] !== done) samples.push([now, done]);
  while (samples.length > 2 && now - samples[0][0] > 20000) samples.shift();
  const [startTime, startFrames] = samples[0];
  const [lastTime, lastFrames] = samples[samples.length - 1];
  // Wait for a few seconds of steady progress before promising anything.
  if (lastTime - startTime < 4000 || lastFrames <= startFrames) return "";
  const perSecond = (lastFrames - startFrames) / ((lastTime - startTime) / 1000);
  const seconds = (/** @type {AnalysisJob} */ (job).total_frames - done) / perSecond;
  if (seconds < 50) return "less than a minute left";
  return `about ${Math.round(seconds / 60)} min left`;
}
/** @param {number} [delay] milliseconds */
function scheduleAnalysisPoll(delay = 1200) {
  clearTimeout(analysis.pollTimer ?? undefined);
  analysis.pollTimer = setTimeout(pollAnalysisJob, delay);
}
async function pollAnalysisJob() {
  const id = analysis.job?.id;
  const generation = analysis.generation;
  if (!id || analysis.pollingGeneration === generation) return;
  analysis.pollingGeneration = generation;
  try {
    const job = await api(`/api/analysis/${encodeURIComponent(id)}`);
    if (generation !== analysis.generation || analysis.job?.id !== id) return;
    acceptAnalysisJob(job);
  } catch (error) {
    if (generation !== analysis.generation || analysis.job?.id !== id) return;
    if (/** @type {ApiError} */ (error).status === 404) {
      analysis.job = null;
      analysis.error =
        "This analysis stopped, most likely because Vantage restarted. Finished games are in Your games; upload the video again to analyze it.";
      analysis.connectionError = false;
      rememberAnalysisJob(null);
    } else {
      analysis.error =
        "Connection to the local analyzer was interrupted. Reconnecting…";
      analysis.connectionError = true;
      scheduleAnalysisPoll(3000);
    }
    renderAnalysis();
  } finally {
    if (analysis.pollingGeneration === generation)
      analysis.pollingGeneration = null;
  }
}
async function restoreAnalysisJob() {
  let id;
  try {
    id = localStorage.getItem(ANALYSIS_STORAGE_KEY);
  } catch {
    return;
  }
  if (
    !id ||
    !/^[a-zA-Z0-9_-]{1,100}$/.test(id) ||
    analysis.job ||
    analysis.uploading
  )
    return;
  // A stand-in until the server answers for the job, counts and all.
  analysis.job = /** @type {AnalysisJob} */ ({
    id,
    name: "Previous video analysis",
    status: "preparing",
    stage: "Reconnecting",
    progress: null,
  });
  renderAnalysis();
  await pollAnalysisJob();
}
/** @param {File | undefined} file */
async function uploadAnalysisVideo(file) {
  if (!file || analysis.uploading || (analysis.job && !analysisTerminal()))
    return;
  if (!analysis.available) {
    openAnalysisPanel();
    return;
  }
  resetAnalysis();
  openAnalysisPanel();
  if (!/\.(mp4|mov|m4v|webm|avi)$/i.test(file.name)) {
    analysis.error = "Choose an MP4, MOV, M4V, WebM or AVI video.";
    renderAnalysis();
    return;
  }
  if (!file.size || file.size > analysis.maxBytes) {
    analysis.error = `Choose a non-empty video smaller than ${sizeLabel(analysis.maxBytes)}.`;
    renderAnalysis();
    return;
  }
  const generation = analysis.generation;
  analysis.uploading = true;
  analysis.uploadName = file.name;
  renderAnalysis();
  try {
    // A server that refuses the upload closes the connection mid-file, which looks like a
    // network error, so check the session before sending hundreds of megabytes.
    const session = await api("/api/account").catch(() => null);
    if (session && !session.account) {
      analysis.uploading = false;
      leaveForSignIn();
      return;
    }
    const job = await new Promise((/** @type {(job: AnalysisJob) => void} */ resolve, reject) => {
      const xhr = new XMLHttpRequest();
      analysis.xhr = xhr;
      xhr.open("POST", `/api/analysis?name=${encodeURIComponent(file.name)}`);
      xhr.setRequestHeader("Content-Type", "application/octet-stream");
      xhr.setRequestHeader("Accept", "application/json");
      // At least 15 minutes, and long enough for the whole file at 1 MB/s (slow Wi-Fi): a 4 GB
      // recording gets about 67 minutes.
      xhr.timeout = Math.max(15 * 60 * 1000, Math.ceil(file.size / 1_000_000) * 1000);
      xhr.upload.addEventListener("progress", (event) => {
        if (generation !== analysis.generation) return;
        analysis.uploadProgress = event.lengthComputable
          ? event.loaded / event.total
          : null;
        renderAnalysis();
      });
      xhr.addEventListener("load", () => {
        let response;
        try {
          response = JSON.parse(xhr.responseText);
        } catch {
          reject(
            new Error("The analyzer returned an unreadable upload response."),
          );
          return;
        }
        if (xhr.status >= 200 && xhr.status < 300) resolve(response);
        else if (xhr.status === 401 && response.code === "signed_out") {
          leaveForSignIn();
          reject(new Error(response.error));
        } else
          reject(
            new Error(
              response.error ||
                "The video could not be uploaded. Please try again.",
            ),
          );
      });
      xhr.addEventListener("error", () =>
        reject(
          new Error(
            "Could not reach the local analyzer. Check that the app is running, then try again.",
          ),
        ),
      );
      xhr.addEventListener("timeout", () =>
        reject(new Error("The upload timed out. Try a smaller video.")),
      );
      xhr.addEventListener("abort", () =>
        reject(new Error("Upload cancelled.")),
      );
      xhr.send(file);
    });
    if (generation !== analysis.generation) return;
    analysis.uploading = false;
    analysis.xhr = null;
    acceptAnalysisJob(job);
  } catch (error) {
    if (generation !== analysis.generation) return;
    analysis.uploading = false;
    analysis.xhr = null;
    analysis.error = /** @type {Error} */ (error).message || "The video could not be uploaded.";
    renderAnalysis();
  }
}
// A corner may be marked a little outside the frame, in a border drawn around it: a fence or
// corner mount often cuts one corner off just past the edge, and a stand-in mark inside the
// frame would skew the court. The border is this share of the frame's shorter side, as the server
// allows (config.py court.corner_margin_fraction) and the iPhone app draws it.
const CORNER_MARGIN_FRACTION = 0.12;
/** @param {AnalysisVideo} video */
function cornerMargin(video) {
  // Rounded down, so every whole-pixel corner allowed here is inside the server's margin too.
  return Math.floor(CORNER_MARGIN_FRACTION * Math.min(video.width, video.height));
}
/** @param {number[] | null} point @param {AnalysisVideo} video @returns {point is number[]} */
function validCorner(point, video) {
  const margin = cornerMargin(video);
  return (
    Array.isArray(point) &&
    point.length === 2 &&
    point.every(Number.isFinite) &&
    point[0] >= -margin &&
    point[0] < video.width + margin &&
    point[1] >= -margin &&
    point[1] < video.height + margin
  );
}
/** Whether segment ab crosses segment cd. @param {number[]} a @param {number[]} b @param {number[]} c @param {number[]} d */
function segmentsCross(a, b, c, d) {
  /** @param {number[]} p @param {number[]} q @param {number[]} r */
  const cross = (p, q, r) => (q[0] - p[0]) * (r[1] - p[1]) - (q[1] - p[1]) * (r[0] - p[0]);
  const d1 = cross(a, b, c);
  const d2 = cross(a, b, d);
  const d3 = cross(c, d, a);
  const d4 = cross(c, d, b);
  return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0));
}

// What's wrong with four placed corners, and which of them it's about (the step pills and the
// mini court flag those), or null.
/** @param {(number[] | null)[]} corners @param {AnalysisVideo} video */
function calibrationProblem(corners, video) {
  if (!corners.every((point) => validCorner(point, video))) return null;
  for (let i = 0; i < 4; i++) {
    for (let j = i + 1; j < 4; j++) {
      if (Math.hypot(corners[i][0] - corners[j][0], corners[i][1] - corners[j][1]) < 10) {
        return { corners: [i, j],
          text: "Two corners sit on the same spot. Place each mark on a distinct outer court corner." };
      }
    }
  }
  if (segmentsCross(corners[0], corners[1], corners[2], corners[3]) ||
      segmentsCross(corners[1], corners[2], corners[3], corners[0])) {
    return { corners: [0, 1, 2, 3],
      text: "Corners cross over each other. Click around the outer perimeter in order: 1 near-left → 2 near-right → 3 far-right → 4 far-left." };
  }
  return null;
}

function renderCalibration() {
  const job = analysis.job;
  if (job?.status !== "awaiting_calibration" || !job.video) return;
  const video = job.video;
  $("calibration-loading").hidden = analysis.previewReady;
  const next = analysis.corners.findIndex(
    (point) => !validCorner(point, video),
  );
  const problem = next === -1 ? calibrationProblem(analysis.corners, video) : null;
  const issue = problem?.text || "";
  $("calibration-warning").textContent = issue;
  $("calibration-warning").hidden = !issue;
  // A corner caught up in the problem is flagged, not ticked: four green ticks above the red
  // warning said the marking was fine.
  const cornerState = (/** @type {number} */ idx) => problem?.corners.includes(idx) ? "invalid"
    : validCorner(analysis.corners[idx], video) ? "done" : idx === next ? "active" : "pending";
  document.querySelectorAll("[data-corner-step]").forEach((pill) => {
    const idx = Number(pill.dataset.cornerStep);
    const stateName = cornerState(idx);
    pill.dataset.state = stateName;
    /** @type {HTMLElement} */ (pill.querySelector("span")).textContent =
      stateName === "invalid" ? "!" : stateName === "done" ? "✓" : String(idx + 1);
  });
  document.querySelectorAll("[data-mini-corner]").forEach((dot) => {
    const idx = Number(dot.dataset.miniCorner);
    const stateName = cornerState(idx);
    dot.dataset.state = stateName;
    /** @type {SVGTextElement} */ (dot.querySelector("text")).textContent = stateName === "invalid" ? "!" : String(idx + 1);
  });
  $("calibration-instruction").textContent = issue
    ? "Drag the corners so the outline traces the outer court, or start again with Reset."
    : next === -1
      ? "All four corners selected. Drag a corner to adjust it, then run analysis."
      : `Select corner ${next + 1}: ${CORNER_NAMES[next]}.`;
  $("calibration-video-meta").textContent =
    `${video.width} × ${video.height} · ${time(video.duration_s)} · ${Number(video.fps).toFixed(1)} fps`;
  $("analysis-start").disabled =
    next !== -1 || Boolean(issue) || !analysis.previewReady || analysis.actionBusy;
  $("analysis-start").textContent = analysis.actionBusy
    ? "Starting analysis…"
    : "Run analysis";
  $("calibration-undo").disabled =
    analysis.corners.every((point) => !point) || analysis.actionBusy;
  $("calibration-reset").disabled =
    analysis.corners.every((point) => !point) || analysis.actionBusy;
  const overlay = $("calibration-overlay");
  const margin = cornerMargin(video);
  overlay.setAttribute(
    "viewBox",
    `${-margin} ${-margin} ${video.width + 2 * margin} ${video.height + 2 * margin}`,
  );
  const ns = "http://www.w3.org/2000/svg";
  // The video's own edge, dashed, so the border around it reads as outside the recording.
  const edge = document.createElementNS(ns, "rect");
  edge.setAttribute("width", video.width);
  edge.setAttribute("height", video.height);
  edge.setAttribute("class", "calibration-edge");
  /** @type {SVGElement[]} */
  const nodes = [edge];
  const points = analysis.corners.filter((point) => validCorner(point, video));
  if (points.length > 1) {
    const outline = document.createElementNS(
      ns,
      points.length === 4 ? "polygon" : "polyline",
    );
    outline.setAttribute(
      "points",
      points.map((point) => point.join(",")).join(" "),
    );
    outline.setAttribute("class", issue ? "calibration-outline is-invalid" : "calibration-outline");
    nodes.push(outline);
  }
  const radius = Math.max(video.width, video.height) * 0.013;
  analysis.corners.forEach((point, index) => {
    if (!validCorner(point, video)) return;
    const circle = document.createElementNS(ns, "circle");
    circle.setAttribute("cx", point[0]);
    circle.setAttribute("cy", point[1]);
    circle.setAttribute("r", radius);
    circle.setAttribute("class", "calibration-point");
    const label = document.createElementNS(ns, "text");
    label.setAttribute("x", point[0]);
    label.setAttribute("y", point[1]);
    label.setAttribute("font-size", radius * 1.3);
    label.setAttribute("class", "calibration-point-label");
    label.textContent = String(index + 1);
    nodes.push(circle, label);
  });
  overlay.replaceChildren(...nodes);
  overlay.setAttribute(
    "aria-label",
    `${points.length} of 4 court corners selected. ${$("calibration-instruction").textContent}`,
  );
}
function writeCornerInputs() {
  analysis.corners.forEach((point, index) => {
    $("corner-" + index + "-x").value = point ? String(point[0]) : "";
    $("corner-" + index + "-y").value = point ? String(point[1]) : "";
  });
  renderCalibration();
}
async function startVideoAnalysis() {
  const job = analysis.job;
  if (
    job?.status !== "awaiting_calibration" ||
    analysis.actionBusy ||
    !analysis.previewReady ||
    !analysis.corners.every((point) => validCorner(point, job.video)) ||
    Boolean(calibrationProblem(analysis.corners, job.video))
  )
    return;
  invalidateAnalysisRequests();
  const generation = analysis.generation;
  analysis.actionBusy = true;
  analysis.error = "";
  renderAnalysis();
  try {
    const result = await api(
      `/api/analysis/${encodeURIComponent(job.id)}/start`,
      {
        corners: analysis.corners,
        synthetic: !$("analysis-synthetic-field").hidden && $("analysis-synthetic").checked,
      },
    );
    if (generation !== analysis.generation) return;
    analysis.actionBusy = false;
    acceptAnalysisJob(result);
  } catch (error) {
    if (generation !== analysis.generation) return;
    analysis.actionBusy = false;
    analysis.error =
      /** @type {Error} */ (error).message ||
      "Could not start analysis. Check the four court corners.";
    renderAnalysis();
  }
}
async function cancelVideoAnalysis() {
  if (analysis.actionBusy || analysis.cancelling) return;
  if (analysis.uploading) {
    const xhr = analysis.xhr;
    invalidateAnalysisRequests();
    analysis.xhr = null;
    analysis.uploading = false;
    analysis.error = "Upload cancelled. Choose a video to start again.";
    xhr?.abort();
    renderAnalysis();
    return;
  }
  const id = analysis.job?.id;
  if (!id || analysisTerminal()) return;
  // Before Run analysis there's nothing to show for a cancelled job, so the panel just closes
  // (its close handler forgets the job) instead of opening an "Analysis cancelled" page.
  const beforeStart = /** @type {AnalysisJob} */ (analysis.job).status === "awaiting_calibration";
  invalidateAnalysisRequests();
  const generation = analysis.generation;
  analysis.actionBusy = true;
  analysis.cancelling = true;
  analysis.error = "";
  renderAnalysis();
  try {
    const job = await api(`/api/analysis/${encodeURIComponent(id)}/cancel`, {});
    if (generation !== analysis.generation) return;
    analysis.actionBusy = false;
    acceptAnalysisJob(job, false);
    if (beforeStart && job.status === "cancelled" && $("analysis-dialog").open) {
      $("analysis-dialog").close();
      notice("Analysis cancelled. Your video wasn’t analyzed.");
    }
  } catch (error) {
    if (generation !== analysis.generation) return;
    analysis.actionBusy = false;
    analysis.cancelling = false;
    analysis.error =
      /** @type {Error} */ (error).message ||
      "Could not cancel this job. Reconnect to check its status.";
    analysis.connectionError = true;
    renderAnalysis();
    scheduleAnalysisPoll(2000);
  }
}
async function openCompletedAnalysis() {
  const job = analysis.job;
  if (job?.status !== "completed" || !job.session_id || analysis.openingResult)
    return;
  if (!$("analysis-dialog").open) $("analysis-dialog").showModal();
  analysis.openingResult = true;
  analysis.error = "";
  renderAnalysis();
  try {
    await refreshLibrary();
    await navigate(gamePath(job.session_id));
    if (state.session?.id !== job.session_id)
      throw new Error(
        "Could not open the completed game. Please try View results again.",
      );
    $("analysis-dialog").close();
    analysis.dismissed = true;
    rememberAnalysisJob(null);
    notice(
      "Analysis complete. Your game is saved with its replay and coaching.",
    );
    $("main").scrollIntoView({ behavior: "smooth", block: "start" });
  } catch (error) {
    analysis.error = /** @type {Error} */ (error).message || "Could not open the coaching results.";
  } finally {
    analysis.openingResult = false;
    renderAnalysis();
  }
}

for (const id of ["upload-button", "games-upload"]) {
  $(id).addEventListener("click", openAnalysisPanel);
}
// Coming back to the tab picks up games added meanwhile, such as a command-line analysis saved
// into the same folder, so the library needs no Refresh button.
let libraryCheckedAt = 0;
document.addEventListener("visibilitychange", () => {
  if (document.visibilityState !== "visible" || !account.started) return;
  if (document.body.classList.contains("is-auth")) return; // Signed out.
  if (Date.now() - libraryCheckedAt < 5000) return;
  libraryCheckedAt = Date.now();
  void refreshLibrary();
});
$("analysis-close").addEventListener("click", () =>
  $("analysis-dialog").close(),
);
// You cancelled it, so once the panel closes there's nothing left to review: no "Analysis
// cancelled" banner over Your games, and none after a reload. Otherwise the banner, hidden while
// the panel was open, comes back to show the job.
$("analysis-dialog").addEventListener("close", () => {
  if (analysis.job?.status === "cancelled") resetAnalysis();
  else renderAnalysis();
});
$("analysis-choose-file").addEventListener("click", () =>
  $("analysis-file").click(),
);
$("analysis-file").addEventListener("change", (/** @type {FileChoiceEvent} */ event) => {
  const file = event.target.files[0];
  event.target.value = "";
  void uploadAnalysisVideo(file);
});
$("analysis-drop-zone").addEventListener("dragover", (/** @type {DragEvent & { currentTarget: HTMLElement }} */ event) => {
  event.preventDefault();
  event.currentTarget.classList.add("drag-over");
});
$("analysis-drop-zone").addEventListener("dragleave", (/** @type {DragEvent & { currentTarget: HTMLElement }} */ event) =>
  event.currentTarget.classList.remove("drag-over"),
);
$("analysis-drop-zone").addEventListener("drop", (/** @type {DragEvent & { currentTarget: HTMLElement, dataTransfer: DataTransfer }} */ event) => {
  event.preventDefault();
  event.currentTarget.classList.remove("drag-over");
  if (event.dataTransfer.files.length !== 1) {
    analysis.error = "Choose one video at a time.";
    renderAnalysis();
    return;
  }
  void uploadAnalysisVideo(event.dataTransfer.files[0]);
});
$("analysis-preview").addEventListener("load", () => {
  if (analysis.job?.id !== analysis.previewId) return;
  analysis.previewReady = true;
  renderCalibration();
});
$("analysis-preview").addEventListener("error", () => {
  if (analysis.job?.status !== "awaiting_calibration") return;
  analysis.previewReady = false;
  analysis.error =
    "The court preview could not load. Retry the connection before selecting corners.";
  analysis.connectionError = true;
  renderAnalysis();
});
// Corners: press to place the next one, or on a placed one to pick it up, then drag to adjust.
// While the pointer is down, a loupe magnifies the frame around it, so a finger on a phone can
// still put a corner exactly on the line's end.
/** @type {{ index: number, pointer: number | null }} the corner being dragged, and by which pointer */
const calibrationDrag = { index: -1, pointer: null };
// The video pixel under the pointer; `rect` is the whole frame, border included.
/** @param {PointerEvent} event @param {DOMRect} rect @param {AnalysisVideo} video */
function calibrationPoint(event, rect, video) {
  const margin = cornerMargin(video);
  const clamp = (/** @type {number} */ value, /** @type {number} */ max) => Math.max(-margin, Math.min(max + margin - 1, Math.round(value)));
  return [
    clamp(((event.clientX - rect.left) / rect.width) * (video.width + 2 * margin) - margin, video.width),
    clamp(((event.clientY - rect.top) / rect.height) * (video.height + 2 * margin) - margin, video.height),
  ];
}
/** @param {number[]} point @param {DOMRect} rect @param {AnalysisVideo} video */
function showCalibrationLoupe(point, rect, video) {
  const loupe = $("calibration-loupe");
  const preview = $("analysis-preview");
  const zoom = 3;
  const size = Math.round(Math.min(120, Math.max(84, rect.height * 0.5)));
  const gap = 26;
  // The pointer and the image within the frame, which has the border around the video.
  const margin = cornerMargin(video);
  const across = video.width + 2 * margin;
  const down = video.height + 2 * margin;
  const x = ((point[0] + margin) / across) * rect.width;
  const y = ((point[1] + margin) / down) * rect.height;
  const image = {
    left: (margin / across) * rect.width,
    top: (margin / down) * rect.height,
    width: (video.width / across) * rect.width,
    height: (video.height / down) * rect.height,
  };
  loupe.style.width = loupe.style.height = `${size}px`;
  loupe.style.backgroundImage = `url("${preview.currentSrc || preview.src}")`;
  loupe.style.backgroundSize = `${image.width * zoom}px ${image.height * zoom}px`;
  loupe.style.backgroundPosition =
    `${size / 2 - (x - image.left) * zoom}px ${size / 2 - (y - image.top) * zoom}px`;
  // Above the pointer, else below it, else beside it (a short phone frame), inside the frame.
  let left = x - size / 2;
  let top = y - size - gap;
  if (top < 4) top = y + gap;
  if (top + size > rect.height - 4) {
    top = Math.max(4, Math.min(rect.height - size - 4, y - size / 2));
    left = x < rect.width / 2 ? x + gap : x - size - gap;
  }
  left = Math.max(4, Math.min(rect.width - size - 4, left));
  loupe.style.transform = `translate(${left}px, ${top}px)`;
  loupe.hidden = false;
}
function endCalibrationDrag() {
  if (calibrationDrag.index === -1) return;
  calibrationDrag.index = -1;
  calibrationDrag.pointer = null;
  $("calibration-loupe").hidden = true;
  $("calibration-overlay").classList.remove("is-dragging");
  writeCornerInputs();
}
$("calibration-overlay").addEventListener("pointerdown", (/** @type {PointerEvent & { currentTarget: SVGSVGElement }} */ event) => {
  if (
    !analysis.previewReady ||
    analysis.actionBusy ||
    analysis.job?.status !== "awaiting_calibration" ||
    (event.pointerType === "mouse" && event.button !== 0)
  )
    return;
  const video = analysis.job.video;
  const overlay = event.currentTarget;
  const rect = overlay.getBoundingClientRect();
  const point = calibrationPoint(event, rect, video);
  // A placed corner within reach of the pointer (24 px on screen) is picked up, nearest first.
  const reach = (24 / rect.width) * (video.width + 2 * cornerMargin(video));
  let index = -1;
  let nearest = Infinity;
  analysis.corners.forEach((corner, i) => {
    if (!validCorner(corner, video)) return;
    const distance = Math.hypot(corner[0] - point[0], corner[1] - point[1]);
    if (distance <= reach && distance < nearest) [index, nearest] = [i, distance];
  });
  if (index === -1) {
    index = analysis.corners.findIndex((corner) => !validCorner(corner, video));
    if (index === -1) return;
    analysis.corners[index] = point;
  }
  event.preventDefault();
  overlay.setPointerCapture(event.pointerId);
  calibrationDrag.index = index;
  calibrationDrag.pointer = event.pointerId;
  overlay.classList.add("is-dragging");
  renderCalibration();
  // A corner just placed or picked up.
  showCalibrationLoupe(/** @type {number[]} */ (analysis.corners[index]), rect, video);
});
$("calibration-overlay").addEventListener("pointermove", (/** @type {PointerEvent & { currentTarget: SVGSVGElement }} */ event) => {
  if (calibrationDrag.index === -1 || event.pointerId !== calibrationDrag.pointer) return;
  const video = analysis.job?.video;
  if (!video) return endCalibrationDrag();
  const rect = event.currentTarget.getBoundingClientRect();
  analysis.corners[calibrationDrag.index] = calibrationPoint(event, rect, video);
  renderCalibration();
  showCalibrationLoupe(/** @type {number[]} */ (analysis.corners[calibrationDrag.index]), rect, video);
});
for (const type of ["pointerup", "pointercancel", "lostpointercapture"])
  $("calibration-overlay").addEventListener(type, endCalibrationDrag);
for (let index = 0; index < 4; index++) {
  for (const axis of ["x", "y"])
    $("corner-" + index + "-" + axis).addEventListener("input", () => {
      const x = $("corner-" + index + "-x").value;
      const y = $("corner-" + index + "-y").value;
      analysis.corners[index] =
        x !== "" && y !== "" ? [Number(x), Number(y)] : null;
      renderCalibration();
    });
}
$("calibration-undo").addEventListener("click", () => {
  for (let index = 3; index >= 0; index--)
    if (analysis.corners[index]) {
      analysis.corners[index] = null;
      break;
    }
  writeCornerInputs();
});
$("calibration-reset").addEventListener("click", () => {
  analysis.corners = [null, null, null, null];
  writeCornerInputs();
});
/** @type {number | null} */
let previewSeekTimer = null;
$("calibration-frame-time").addEventListener("input", (/** @type {Event & { target: HTMLInputElement }} */ event) => {
  const seconds = Number(event.target.value) || 0;
  $("calibration-frame-label").textContent = time(seconds);
  clearTimeout(previewSeekTimer ?? undefined);
  previewSeekTimer = setTimeout(() => {
    const job = analysis.job;
    if (job?.status !== "awaiting_calibration") return;
    analysis.previewReady = false;
    renderCalibration();
    const query = seconds > 0 ? `?at=${encodeURIComponent(seconds.toFixed(1))}` : "";
    $("analysis-preview").src = `/api/analysis/${encodeURIComponent(job.id)}/preview${query}`;
  }, 140);
});
// Developer mode shows QA tools players don't need, such as labelling an upload as synthetic
// footage (an animation, not a recorded match). ?developer=1 on any Vantage page turns it on in
// this browser until ?developer=0; without it the label was a stray checkbox above Run analysis.
const DEVELOPER_KEY = "vantage.developer";
function developerMode() {
  const flag = new URLSearchParams(window.location.search).get("developer");
  if (flag === "1" || flag === "0") writeStorage(DEVELOPER_KEY, flag === "1" ? "1" : "");
  return readStorage(DEVELOPER_KEY) === "1";
}
$("analysis-synthetic-field").hidden = !developerMode();
$("analysis-start").addEventListener("click", startVideoAnalysis);
$("analysis-cancel").addEventListener("click", cancelVideoAnalysis);
$("analysis-view-results").addEventListener("click", openCompletedAnalysis);
$("analysis-another").addEventListener("click", resetAnalysis);
$("analysis-banner-open").addEventListener("click", () => {
  if (analysis.job?.status === "completed") void openCompletedAnalysis();
  else openAnalysisPanel();
});
$("analysis-banner-dismiss").addEventListener("click", () => {
  if (!analysisTerminal()) return;
  analysis.dismissed = true;
  rememberAnalysisJob(null);
  renderAnalysis();
});
$("analysis-retry").addEventListener("click", async () => {
  analysis.error = "";
  analysis.connectionError = false;
  if (analysis.job) {
    if (
      analysis.job.status === "awaiting_calibration" &&
      !analysis.previewReady
    ) {
      $("analysis-preview").src =
        `/api/analysis/${encodeURIComponent(analysis.job.id)}/preview?retry=${Date.now()}`;
    }
    await pollAnalysisJob();
  } else {
    try {
      configureAnalysis(await api("/api/config"));
    } catch {
      analysis.error =
        "Could not connect. Check that the local app is running.";
      analysis.connectionError = true;
    }
  }
  renderAnalysis();
});

$("auth-form").addEventListener("submit", (/** @type {SubmitEvent} */ event) => { void submitAuth(event); });
$("auth-retry").addEventListener("click", () => window.location.reload());
$("auth-forgot").addEventListener("click", () => {
  const help = $("auth-forgot-help");
  help.hidden = !help.hidden;
  $("auth-forgot").setAttribute("aria-expanded", String(!help.hidden));
});
$("profile-form").addEventListener("submit", (/** @type {SubmitEvent} */ event) => { void saveProfile(event); });
$("password-form").addEventListener("submit", (/** @type {SubmitEvent} */ event) => { void changePassword(event); });
$("sign-out-button").addEventListener("click", () => { void signOut(); });
// Appearance: System (follow this computer), Light or Dark, saved on this browser by theme.js.
function syncAppearance() {
  const choice = window.vantageTheme ? window.vantageTheme.get() : "system";
  for (const button of document.querySelectorAll("[data-theme-choice]")) {
    button.setAttribute("aria-pressed", String(button.dataset.themeChoice === choice));
  }
}
$("appearance").addEventListener("click", (/** @type {MouseEvent & { target: Element }} */ event) => {
  const button = /** @type {HTMLElement | null} */ (event.target.closest("[data-theme-choice]"));
  if (!button || !window.vantageTheme) return;
  window.vantageTheme.set(/** @type {string} */ (button.dataset.themeChoice));
  syncAppearance();
});
syncAppearance();
document.querySelectorAll("[data-reveal]").forEach((button) => {
  button.addEventListener("click", () => {
    const input = $(/** @type {string} */ (button.dataset.reveal));
    const show = input.type === "password";
    input.type = show ? "text" : "password";
    button.textContent = show ? "Hide" : "Show";
    button.setAttribute("aria-label", `${show ? "Hide" : "Show"} ${button.dataset.label}`);
  });
});
for (const form of ["auth-form", "profile-form", "password-form"]) {
  // Typing in a field clears its message; the next submit checks it again.
  $(form).addEventListener("input", (/** @type {Event & { target: HTMLElement }} */ event) => {
    const error = $(`${event.target.id}-error`);
    if (error) {
      error.hidden = true;
      error.textContent = "";
      event.target.removeAttribute("aria-invalid");
    }
    if (form !== "auth-form") renderAccountButtons();
  });
}

async function initialize() {
  if (window.location.pathname === "/") window.history.replaceState({}, "", "/games");
  state.route = readRoute();
  try {
    account.status = await api("/api/account");
  } catch (error) {
    account.status = null;
    showAuth(/** @type {Error} */ (error).message || "Couldn't reach Vantage. Check that it's running, then try again.",
      { unavailable: true });
    return;
  }
  if (!signedInAccount()) {
    showAuth();
    return;
  }
  account.nextPath = safeNext(window.location.pathname);
  await enterApp();
}

async function startApp() {
  if (account.started) return applyRoute();
  account.started = true;
  state.route = readRoute();
  applyAppLayout();
  loading(true);
  const [config] = await Promise.allSettled([
    api("/api/config"),
    refreshLibrary(),
  ]);
  if (config.status === "fulfilled") {
    state.aiAvailable = Boolean(config.value.ai_available);
    state.aiProvider = config.value.ai_provider === "codex" ? "codex" : "openai-api";
    configureCoach(config.value.coach);
    configureAnalysis(config.value);
  } else {
    analysis.configLoaded = true;
    analysis.configError = "Could not connect to the analyzer. Check that Vantage is running.";
    analysis.connectionError = true;
    renderAnalysis();
  }
  state.booting = false;
  loading(false);
  renderAIMode();
  void restoreAnalysisJob();
  await applyRoute();
}

void initialize();

// index.html loads this file as a module (<script type="module">), so its top-level names, such as
// $, are its own rather than the page's. The empty export tells tools that read the file on its
// own (tsc, CodeQL) the same, where they would otherwise take it for a classic script.
export {};
