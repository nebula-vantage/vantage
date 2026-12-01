// How the page writes numbers, weeks and events.

export const pct = (v) => (v == null ? "–" : `${Math.round(v * 100)}%`);
export const count = (n) => Number(n ?? 0).toLocaleString("en-US");
export const plural = (n, word, many = `${word}s`) => `${count(n)} ${n === 1 ? word : many}`;
/** "Nov 23" for a YYYY-MM-DD day. */
export const dayLabel = (day) =>
  new Date(`${day}T12:00:00Z`).toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: "UTC" });
/** A week by its Monday, or "This week" for the one under way. */
export const weekLabel = (w) => (w.partial ? "This week" : dayLabel(w.week));
export const weekTip = (w) => (w.partial ? "This week so far" : `Week of ${dayLabel(w.week)}`);
export const minutes = (s) => (s == null ? "–" : s < 90 ? `${Math.round(s)} s` : `${Math.round(s / 60)} min`);
export const ago = (iso) => {
  if (!iso) return "never";
  const s = (Date.now() - Date.parse(iso)) / 1000;
  if (s < 90) return "just now";
  if (s < 3600) return `${Math.round(s / 60)} minutes ago`;
  if (s < 86_400) return plural(Math.round(s / 3600), "hour") + " ago";
  return plural(Math.round(s / 86_400), "day") + " ago";
};
export const when = (iso) =>
  new Date(iso).toLocaleString("en-US", { month: "short", day: "numeric", hour: "numeric", minute: "2-digit" });
/** A short, stable name for an anonymous install: "Phone 3fa2". */
export const phoneName = (id) => `Phone ${id.replace(/[^a-z0-9]/gi, "").slice(-4).toLowerCase()}`;

/** What each event means, in words. A new event the app sends shows by its own name until added. */
export const EVENTS = {
  account_created: "Created an account",
  signed_in: "Signed in",
  forgot_password_opened: "Opened Forgot password",
  account_reset: "Reset their account",
  account_opened: "Opened Account",
  profile_updated: "Changed their name or email",
  password_changed: "Changed their password",
  signed_out: "Signed out",
  import_opened: "Opened Photos to add a game",
  game_import_started: "Picked a video to analyze",
  analysis_completed: "Finished an analysis",
  analysis_failed: "Had an analysis fail",
  analysis_cancelled: "Cancelled an analysis",
  court_marking_opened: "Opened court marking",
  court_marked: "Saved a court's corners",
  court_marking_skipped: "Skipped court marking",
  game_opened: "Opened a game",
  sample_game_opened: "Opened the sample game",
  video_played: "Played a game's video",
  video_scrubbed: "Scrubbed a game's video",
  playback_speed_changed: "Changed playback speed",
  overlay_toggled: "Turned boxes and ball trail on or off",
  rally_watched: "Watched a rally",
  player_switched: "Switched between You and Opponent",
  landing_filter_changed: "Filtered landing spots",
  landing_spot_selected: "Picked a landing spot",
  landing_spot_watched: "Watched a landing spot",
  game_renamed: "Renamed a game",
  game_deleted: "Deleted a game",
  recording_opened: "Opened live recording",
  recording_started: "Started a live recording",
  recording_saved: "Saved a live recording",
  recording_discarded: "Discarded a live recording",
  live_overlay_toggled: "Turned the live overlay on or off",
};
export const eventLabel = (name) => EVENTS[name] ?? name.replaceAll("_", " ");
