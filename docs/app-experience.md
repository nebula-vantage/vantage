# Vantage app experience: web and iPhone

The desktop/web app (`pipeline/vantage/web/`) and the iPhone app (`ios/VantageMobile/`) are one
product. They use the same names, the same flow, the same words and the same design tokens.
When you change one of them, check this page and change the other to match, or note here why it
differs.

## Principles

- **One product.** A screen on the iPhone and its web counterpart have the same title, the same
  primary action and the same copy. Platform conventions decide layout only, such as a sidebar on
  desktop and a sheet on iPhone.
- **One primary action per screen.** Secondary actions are text buttons or links. App-wide
  chrome (the web sidebar's Upload video button) doesn't count against a page's content.
- **Everything lives in one place.** Navigation (sidebar, tabs, breadcrumb) plus at most one
  "next step" suggestion; no feature gets two other entry points on the same screen, and no page
  repeats its own title (a game's breadcrumb reads "← Games", not the game's name again).

## Brand and tokens

- **Mark:** the orange V with a slash from the landing page ([nebula-vantage/website](https://github.com/nebula-vantage/website), `index.html`, `icon-logo`).
- **Wordmark:** "vantage." in Bricolage Grotesque Bold with an orange period, as on the landing
  page.
- **Type:** Bricolage Grotesque for headings and numbers, IBM Plex Sans for body text, and IBM
  Plex Mono capitals for eyebrows and labels.

| Token | Value | Dark | Web (`app.css`) | iPhone (`Theme.swift`) |
| --- | --- | --- | --- | --- |
| Background | `#F5F6F8` | `#0E1116` | `--bg` | `Colors.background` |
| Surface | `#FFFFFF` | `#161A20` | `--surface` | `Colors.surface` |
| Ink | `#0F141A` | `#F1F4F7` | `--ink` | `Colors.ink` |
| Secondary text | `#5B6573` | `#9DA5B0` | `--muted` | `Colors.inkSecondary` |
| Tertiary text | `#9096A0` | `#666C75` | `--faint` | `Colors.inkTertiary` |
| Hairline | `#DCE0E6` | `#2A2E34` | `--line` | `Colors.hairline` |
| Track | `#E9ECF0` | `#23262B` | `--track` | `Colors.track` |
| Accent | `#E8590C` | `#E8590C` | `--accent` | `Colors.accent` |
| Positive | `#0F766E` | `#7EE2C9` | `--positive` | `Colors.positive` |
| Error | `#9D3027` | `#EE7671` | `--error` | `Colors.error` |
| Error banner fill / border | `#FFF7F5` / `#E3BBB6` | `#2F1614` / `#662F2C` | `--error-surface` / `--error-line` | `Colors.errorSurface` / `Colors.errorLine` |
| Text on the dark panel | `#C3CCD5` | `#C3CCD5` | `--ink-on-dark` | `Colors.inkOnDark` |
| Brand panel, video | `#151B22` | `#151B22` | `--video` | `Colors.videoBackground` |
| Card radius | 18 | 18 | `--radius` | `Radius.card` |

**Dark theme.** Blob's and Action's dark steps (page, raised surface, text) tinted with Vantage's
cool grey; the accent, the brand panel and the video stay the same. Body text meets WCAG AA on both
backgrounds (secondary text 7.6:1 on the page), and the accent reaches 5.3:1, better than on white.
In dark, the primary button is light with dark text, and a chosen segment or the current page is
lifted a step instead. The web follows the computer's setting unless Account's **Appearance**
(System, Light, Dark) says otherwise; `theme.js` applies it before the first paint. The iPhone app
follows the iPhone's appearance, as iPhone apps do, so it has no Appearance setting of its own.
`test_design_parity.py` checks both palettes.

`pipeline/tests/test_design_parity.py` fails if these colours drift apart.

## Structure

```
First visit  Introduction    iPhone: film a game, import a video or try the sample as a guest
             Create account  Web: create the local library's account
Signed out   Sign in         An account exists and you're signed out
Library      Games           Home: add a video, open a game
             └ Game          Overview · 3D replay · Coaching (iPhone: Overview · Coaching, 3D replay
                             from a card under the video)
             Account         Profile, password, where your games are saved, sign out
```

- **Adding a game** is the one primary action. On the web it's Upload video: the sidebar button
  and the Games upload tile. On iPhone it's the capture card at the top of Games, which holds
  its two ways in side by side, **Record a match** (the camera) and **Import a video** (Photos
  or Files), because the iPhone films as well as imports. The sample game ends with the same card.
- **Delete** removes a saved game (its video and analysis) after a confirmation, "Delete this
  game?": on iPhone from a game's menu on Games (touch and hold) or the game's More menu, on the
  web with Delete game in the game's header (web: "the video and its analysis are removed from
  this computer"). On iPhone it says an original in Photos or Files isn't touched; a match
  recorded with Vantage's camera was never in Photos, so its dialog says the video is only in
  Vantage and offers **Save Video, Then Delete** (it deletes only once the video is in Photos)
  beside Delete Without Saving. The web never deletes a library that is itself a single game's
  folder.
- **Account** opens from your initials: the sidebar account chip on the web, and the avatar
  button in the Games header on iPhone, which shows a person for a guest. **Help & privacy** is
  the round ? button beside it.
- **Game header:** eyebrow `PICKLEBALL · ANALYZED <date>` (`PICKLEBALL · IMPORTED` for a browser
  import, `PICKLEBALL · SYNTHETIC FOOTAGE` for the sample, whose title already says "Sample
  game"), then the game's name as the page title. The web adds the Overview · 3D replay ·
  Coaching tabs beneath it. On a screen 500 px tall or less (a phone held sideways) the web's
  header is one line, the name beside the export actions without the eyebrow and the sentence
  under it, and the tabs stay pinned at the top: switching tabs, or turning the phone sideways
  on a game, scrolls the header away so the video or the 3D court fills the rest of the screen.
  The iPhone puts the Overview · Coaching switch under the video and the 3D replay card; once it
  has scrolled under the toolbar, a compact copy floats at the bottom in glass (stepping aside while
  you scroll down to read, and coming back when you scroll up or reach the end), and choosing a
  section from it brings that section's top into view.
- **Review** on a game's moments plays that moment in its video. A game without a video, such as
  the sample, shows it in the 3D replay instead, opened at that moment: on the iPhone its rallies,
  landing spots and coaching moments do. On the web the sample's video card reads "Watch it in
  3D" and opens the replay, since no video matches synthetic footage; on the iPhone the 3D replay
  card right under it does, so the video card stays a picture. Imported analyses, which have no
  replay, still ask for their video.
- Developer tools such as debug playback appear in debug builds only.

### First visit on iPhone

The three-screen introduction shows what a match review contains, how to position a fixed landscape
camera behind the baseline, and how Vantage analyzes the video on the iPhone. The last screen's
Import a video opens the existing Photos/Files chooser, and its Try the sample game button (a
secondary button, as on the empty Games screen) the synthetic sample game. Skip opens Games from any
step.
After skipping or choosing either action, the next launch opens Games. Existing installations,
including guests with empty libraries, go straight to Games after updating. Anyone can replay the
guide from **Games → Help & privacy → Replay introduction**.

The web app starts with its local library account. It processes uploaded videos on the Vantage
host and can send stills for a requested AI review. Its empty library already offers filming tips
and the sample game.

## Accounts

There is one account per library: per runs directory on the web, per device on iPhone. The
account and the games stay on that computer or iPhone. Nothing is synced between them yet; a
hosted account service can replace the local store later without changing these screens.

- **Web:** `pipeline/vantage/accounts.py` stores the account in `<runs-dir>/.vantage/account.json`
  (mode 0600), so the runs directory must be writable. Passwords are hashed with scrypt (N=2^14,
  r=8, p=5), and sign-in sets an HttpOnly, SameSite=Strict session cookie that lasts 30 days. Every `/api/` and `/media/` request needs that session,
  except the account endpoints themselves.
- **iPhone:** the account is stored in Application Support (left out of backups, because the
  password hash can't be restored with it), with the PBKDF2-SHA256 password hash (600,000
  iterations) in the Keychain. You stay signed in until you sign out.
- On both, the sign-in lockout lives in memory, so restarting the app clears it.

### Shared screens

The sign-in screens have a dark brand panel and a form: side by side on desktop, with the
panel on top on phones (the iPhone app, and the web app below 960 px).

**Brand panel:** background `#151B22` (it runs under the iPhone status bar). The accent mark
(its cut takes the panel colour) and the white wordmark with its accent period, then the headline in white on two
lines, "Your game." / "A new perspective.", then three short lines in `#C3CCD5`, each led by
an accent-coloured line icon (upload arrow, target, check):

- Upload a match from one fixed camera.
- See the rally, the ball and the court.
- Take a focused plan into your next session.

The iPhone's first line is "Film or import a match from one fixed camera.", led by a video camera:
nothing is uploaded there, and Games' capture card says so ("Your videos aren't uploaded").

A perspective court outline (from the web's `auth-court` SVG, with an accent ball) sits at the
bottom of the panel. At accessibility text sizes the iPhone panel keeps only the wordmark and
the headline, so the form still starts on the first screen.

**Form:** on the page background, not in a card. Eyebrow, title (display font), body, then
fields. Field labels are sentence case in IBM Plex Sans SemiBold ("Email", not "EMAIL"). Inputs
are white with a hairline border, 12-point corners and at least 48 points tall; an invalid
field's border turns to the error colour (and so does its focus ring while it's focused, in both
apps) and its message sits under it. Errors that belong to
the whole form ("That email and password don't match.") sit in a tinted banner above the
fields. The primary button spans the form's width. **Forgot password?** sits at the right of
the Password label row.

**Create account.** Shown when there's no account yet.

| Part | Text |
| --- | --- |
| Eyebrow | GET STARTED |
| Title | Create your account |
| Body | Your games, replays and coaching, in one place. |
| Fields | Name ("Your name"), Email ("you@example.com"), Password ("At least 8 characters", with a Show/Hide toggle) |
| Button | Create account (busy: Creating account…) |
| Footnote | Your account and games are saved on this computer. (iPhone: on this iPhone.) |

**Sign in.** Shown when an account exists and you're signed out.

| Part | Text |
| --- | --- |
| Eyebrow | WELCOME BACK |
| Title | Sign in to Vantage |
| Body | Pick up where you left off, {first name}. |
| Fields | Email (filled in with the account's email), Password (Show/Hide toggle) |
| Button | Sign in (busy: Signing in…) |
| Link | Forgot password? |
| Empty fields | An empty email or password is never sent, so it can't count toward the lockout. The iPhone disables Sign in until both have text; the web keeps it enabled (browsers hide autofilled passwords from scripts until you interact) and focuses the empty field. |

**Forgot password.** You can't recover a local account, so this resets it and keeps the games. On
iPhone you can delete the games too, for a phone a club or team shares.

- **Web:** shows inline help: "Run `uv run vantage-app --reset-account` in the terminal where
  you start Vantage, then reload this page. Your games stay in your library."
- **iPhone:** a confirmation titled "Reset your account?" with the message "This removes the
  account from this iPhone so you can create a new one. Your games stay on this iPhone." and a
  destructive "Reset account" button, which keeps the games. With anything to delete (a game, even
  one that couldn't be read, or a video still being analyzed) the message adds "On a shared iPhone,
  you can delete them too." and a second destructive button, "Reset and delete games…", asks again
  before anything goes: "Delete 3 games too?", counting every game on the iPhone that would go,
  "Their videos and analyses are removed from this iPhone with the account. This can't be undone."
  (with "The analysis still running stops." while one runs), with "Delete games and reset"
  (destructive) and Cancel. That resets the account first, then stops an analysis still running
  and deletes every game on the iPhone. If the account can't be reset, nothing is deleted and the
  form says "Your account couldn't be reset. Try again."; if a game can't be deleted, Create
  account says "Your games couldn't all be deleted. Delete any left on Games: touch and hold a
  game.", as Games then does too.

**Validation and errors.** Both apps show these exact strings under the field or form:

| Rule | Message |
| --- | --- |
| Name is 1–80 characters after trimming | Enter your name. |
| Email matches `^[^@\s]+@[^@\s]+\.[^@\s]+$`, up to 254 characters (stored trimmed and lowercased) | Enter a valid email address. |
| Password is 8–128 characters | Use at least 8 characters. |
| Wrong email or password | That email and password don't match. |
| Five wrong passwords within five minutes (at sign-in or as the current password when changing it) lock both for 60 seconds | Too many attempts. Wait a minute and try again. |
| Current password is wrong when changing it | Your current password isn't right. |
| iPhone storage failures | Your account couldn't be saved. Try again. / Your account couldn't be reset. Try again. / Your games couldn't all be deleted. Delete any left on Games: touch and hold a game. |
| Web: the runs directory is read-only | Vantage can't save your account in this library folder. Start Vantage with a --runs-dir you can write to. |
| Web: Vantage isn't running or can't say whether an account exists | Eyebrow VANTAGE, title "Vantage can't open your account", the error ("Couldn't reach Vantage. Check that it's running, then try again." or the account-file recovery message) and a Try again button instead of the form |

### Account screen

| Part | Text |
| --- | --- |
| Title | Account |
| Header | Initials avatar, name, email |
| Profile section | "Profile": Name and Email fields, Save changes button (secondary; enabled once something changes). Confirmation: "Profile saved." |
| Password section | "Password": Current password, New password, Change password button (secondary; enabled once both have text). Confirmation: "Password changed." |
| Storage section | "Where your games live". Web: "Your account and games are saved on this computer. Videos are analyzed here; AI coaching sends still frames only when you ask for a review." iPhone: "Your account and games are saved on this iPhone. Videos are analyzed on the device." |
| Appearance (web) | "Appearance": System, Light and Dark as a segmented control, then "System follows this computer's light or dark setting. Saved on this browser." |
| Sign out | Sign out (secondary button). You return to Sign in with your email filled in. |

The Account screen has no primary button: none of its actions is the one thing you came to do.
On the web it's a page (title "Account" in the page header); on iPhone it's a sheet (title in
the navigation bar, with Done).

## Game names

A game is named from its video's file name, the same way in both apps
(`pipeline/vantage/game_names.py` on the web, VantageKit's `GameName` on iPhone):

- Names that phones and cameras give videos by counter or timestamp (`IMG_4021.MOV`,
  `PXL_20261128_181502.mp4`, `GX010123.MP4`, `C0042.MP4`, `WhatsApp Video 2026-11-28 at
  18.15.02.mp4`, a bare `video.mp4`, screen recordings, UUID exports, and the iPhone app's own
  camera, `Match-2026-11-28T231502-4F2A9C.mov`) become
  "<Weekday> <time of day> game", e.g. "Saturday evening game": morning 5–11, afternoon 12–16,
  evening 17–20, night otherwise. The time comes from the file name when it has one (a Pixel's
  `PXL_` time and the Vantage camera's are UTC, so they're converted; a screen recording's
  "10.05.12 PM" is a 12-hour time), else from
  when the video was recorded (the metadata phones store in it: an iPhone's
  `com.apple.quicktime.creationdate`, else `creation_time`), else from when the game was analyzed.
- So do long names that tools and datasets make rather than people: four or more parts joined by
  underscores or dashes, one of them a code (a four-digit zero-padded number such as `0500`, or a
  number of nine or more digits). `indoor_doubles_fwuks_0500_long_mid_baseline.mp4` read
  "Indoor doubles fwuks 0500 long mid baseline"; it's now named by its day and time. The counters
  people type themselves (`Game_01`, `league-night-week-03`), years and dates aren't codes.
- Any other name is kept as written, without its suffix, with underscores (and dashes, when it
  has no spaces) read as spaces and a capital first letter when it's all lowercase:
  `tuesday-league-final.mov` reads "Tuesday league final", and `round_01.mov` "Round 01".
- A name is judged as it will read: a tab or a run of spaces is one space, and underscores or
  dashes around it don't make it a title (`clip_.mov` and `_video.mp4` are a bare "clip" and
  "video"). A name that would read as a camera's once shown is named by its day and time too, so
  a saved game's name stays the same when the web's games list reads it again.
- Names are at most 120 characters. The web applies the same reading to games saved before this
  rule, so their camera file names read well too.
- **Rename** gives a game a name of your own: on the web, the Rename button beside a saved game's
  title edits it in place (Save, or Escape to cancel); on iPhone, Rename asks in an alert, from
  the game screen's More menu (•••, beside Delete) or a game's menu on Games (touch and hold).
  An empty name goes back to the automatic one. The web
  keeps the name in `name.json` beside the analysis (`POST /api/sessions/:id/name`), never in
  `stats.json`, whose contents the AI coach's evidence and reviews are tied to; the iPhone keeps it
  in `run.json`. The sample game and browser imports can't be renamed.

## Games screen copy

| Part | Text |
| --- | --- |
| Eyebrow | YOUR LIBRARY (web; the iPhone opens on its wordmark, Help and Account) |
| Title | Games (web; on iPhone the navigation title, with "Your games" heading the list) |
| Body | Your game. A clearer picture. A next step. (web) |
| Upload tile | Web: "Bring your game into focus." / "Upload a match video. Review the play. Find your next practice focus." / action "Analyze a video". iPhone capture card, on the brand panel: eyebrow ADD A GAME, "Bring your game into focus." / "Film from behind the baseline, or bring in a match video. Vantage tracks the ball and players on this iPhone." / **Record a match** (orange) and **Import a video**, then "Analyzed on this iPhone. Your videos aren’t uploaded, and no account is needed." While a video is analyzed both wait and the line reads "You can add another game when this analysis finishes." |
| List heading | Your games, with the count ("2 games") once there are games |
| Empty state | "Your next game starts here." / web: "Uploaded games and their analysis stay together in this library."; iPhone: "Each game you add shows its rallies, where the ball landed and a 3D replay, with a practice plan from your coach." followed by three short filming setup tips on web and iPhone (steady baseline mount, four outer corners visible, 1080p 60 fps or club camera clip), under FILMING TIPS on iPhone. |
| Game card | A cover (the video thumbnail, or a court drawing on the dark panel colour) with a white `PICKLEBALL` label at the top left and the duration at the bottom right, each on a dark badge; then "Analyzed <date>" (e.g. "Analyzed Nov 7, 2026"), the name, a dot-led status line, and a footer ending "Open game →". The web's status line is the tracking quality ("Analysis ready to review") and its footer starts with "Replay + coaching"; the iPhone shows detected rallies and net crossings once the court is marked ("4 rallies · 46 crossings detected"; before that "Court not marked", or "Measuring…" while it's measured), then the share of frames with the ball tracked (adding "limited evidence" under 30%, or "No ball track" when none was established). |
| Sample | Named "Sample game" everywhere, with the eyebrow `PICKLEBALL · SYNTHETIC FOOTAGE`. Both apps offer it once: in the empty state when the library is empty (web: "Just looking around? Explore the sample game."; iPhone: an Explore the sample game button above the tips), otherwise next to the game count (web) or as "Explore the sample game →" under the games (iPhone). It's the same synthetic game in both: the web's `demo-stats.json`, which the iPhone bundles as `sample-game-stats.json` (`test_design_parity.py` keeps them identical). It has no video, so its video card shows the court on the video colour with "Synthetic footage · Not a recorded match." beneath. On iPhone it ends with Games' capture card: Import a video opens the same Photos or Files choice and Record a match the camera, and either goes back to Games, where the import shows its progress. |

## Game screen

Both apps open a game on its Overview: the video with the detection overlays, then its stats.
On iPhone, **Overview** and **Coaching** switch under the video, which stays in place for both,
as the web's tabs keep the same video (see [Coaching](#coaching)).
The web plays the game's own recording, with its sound, and draws the overlays over it as it
plays (player boxes, the ball's fading trail, bounce calls), frame-accurate when paused or
after a seek; its full-screen button (the video's top left) takes the overlays along.

| Part | Text |
| --- | --- |
| Game tiles | The web shows estimated rallies, net crossings, ball coverage and projected speed. On iPhone, a game whose court isn't marked yet starts its Overview with the next step ("Next step", "Mark the court to measure this game", **Mark the court**), then **Clip stats** as rows (video length, frames analyzed, ball tracked with "x of y frames", and frames with a possible ball). After marking, **Game summary** ("Both sides") comes first: rallies detected, the longest rally and projected speed ("Court-plane estimate") in large numbers, then net crossings detected, bounces detected and the average rally as rows, including zero detected events, with a separate warning when tracking is sparse. Projected speed and rally length stay unavailable when there are no usable observations to calculate them. The clip stats then fold into About these estimates. These are detections, not official counts. |
| Landing spots | "Landing spots", "Both sides". Filters All, Inside, Outside and Close calls with their counts; a close call (within the line tolerance either way) is only under Close calls, so the other three add up to All. Only marks within 0.8 m of the lines are drawn, with "3 of 7 estimated landings shown" under the court. Selecting a mark shows when and how it was called ("0:32 · Close call (projected OUT)") and where it landed ("Outside boundary · 0.1 m from line"), with a button to play it from a second before ("Watch at 0:31", the web adding ↗, or "Inspect in 3D ↗" without video). A filter that hides the selected mark selects its first one. Then the legend and "Estimated locations, not verified line calls." |
| Where players stood (iPhone) | "Where players stood", "Both sides": a heat map of everyone's feet on the court, ten times a second, beside each side's share of time at the kitchen line (the coach's positioning zones: within the kitchen plus 0.9 m, transition, or 5.2 m or more from the net at the baseline), the transition and baseline shares, and with two on a side, "Both at the line 28% of the time". Footnote: "Feet of everyone on the court, ten times a second. Estimates: nobody is identified, and anyone standing on the court counts." |
| Rallies (iPhone) | Each rally's shots, when it ran and the share of it with the ball seen; tapping one plays it from its start. |
| Toolbar (iPhone) | **Share game** (an annotated video or a stats image) is its own button, one tap away, beside the More menu (•••), which holds Mark the court (Adjust the court once marked), Share original video, Rename and Delete. The sample game has neither. |
| Video (iPhone) | The video with its boxes and the ball's trail. Its controls float over the bottom of the picture in glass and fade three seconds into playback: Play, the scrubber, the time, the speed (1×, 0.5×, 0.25×) and, beside the speed, a switch for the boxes and the ball's trail, to see footwork and contact clean (filled while they're drawn; VoiceOver reads "Boxes and ball trail", Shown or Hidden). The choice holds from game to game and across launches. |
| Estimates | "About these estimates", folded, labelled with the evidence ("Estimated observations", "Limited evidence" or "Insufficient evidence"): on iPhone the clip stats first, then what that means for reading the numbers, "41% of video frames have an observed ball. Coverage describes visibility, not the accuracy of a shot or bounce call.", the analysis's caveats, and that the estimates don't identify anyone, diagnose technique or establish official points. With insufficient evidence the iPhone also says so in the game summary, whose averages read "—". |

**Court marking.** Stats need the court's four outer corners, marked near-left, near-right,
far-right, far-left, where "near" is the end closest to the camera. The web asks for them before
analysis. The iPhone asks as soon as a video is imported, while it's analyzed. Both show the next
corner on a mini court, place a corner where it's touched or clicked, move it by dragging with a
magnifier, offer a frame picker for a clearer view, and refuse corners that cross or share a spot
(flagging the corners concerned in the error colour). The video sits inside a dark border 12% of
its shorter side wide, its own edge dashed: a corner that a steep or fence mount cuts off just out
of view is marked there, where its two lines would meet ("A corner just out of view? Mark it in
the dark border, where its two lines would meet."), and the analysis accepts it
(`court.corner_margin_fraction` in `pipeline/vantage/config.py`).
The iPhone's Skip analyzes without the court; the game screen then explains what marking it adds,
with "Mark the court" (and "Adjust the court" in its More menu) to mark it later. The iPhone keeps
the corners in `calibration.json` beside the detections and measures the game from them on the
device (VantageKit's `GameStats.compute`, the desktop pipeline's court, trajectory, bounce and
stats code ported with parity fixtures), writing `stats.json` as the desktop does, and where
players stood (`positions.json`, VantageKit's `CourtPositions`, sampled as the desktop coach's
positioning evidence). With the court marked, the video boxes only people on or beside the court,
as on the web.

## Coaching

Both apps coach a game from its measurements with the same coach: the web's local coach
(`pipeline/vantage/coaching.py`), which the iPhone runs as VantageKit's `Coach`, a Swift port
whose reports and answers `tools/coreml/make_coaching_fixtures.py` checks word for word. It reads
only the game's statistics, describes the session (both sides, nobody identified) and suggests
drills to try, not diagnoses. On the iPhone it runs on the device: no model, no network, nothing
uploaded. Coaching needs the court marked; before that, the iPhone's Coaching offers "Mark the
court for coaching". The same sections, top to bottom:

| Part | Text |
| --- | --- |
| Focus | "Coaching focus": Consistency, Placement, Video review (the web's segmented control, the iPhone's chips, as Landing spots' filters). It reorders the insights and moments and changes the plan; the evidence stays the same. A game opens on Consistency. |
| Coaching note | "Coaching note", the report's headline and summary ("Synthetic demo data — this is not an analysis of a real match." first for the sample), and "View practice plan". |
| Session insights | "Session insights", "Estimated": up to three numbered insights, each with the measurements it rests on ("Observed video frames: 66.0%") and, with a video, "Review at 0:44", which plays its moment. |
| Review moments | "Review moments", "Video evidence", "Revisit an exchange or check a candidate landing.": up to three moments, each with its start, title and reason, and Play with a video. The sample game has no video, so both apps play its moments in the 3D replay. |
| Practice plan | "Practice plan" with its length ("15 min plan"), "A focused plan for your next session. Check off each drill as you go.", each drill's checkbox, length and why, then "How to practice" (open on the first drill) with its steps and "Aim for: …". The progress line ("1 of 2 drills completed", "· Nice work." once all are done) and where the checklist is saved: "Saved on this browser", or "Saved on this iPhone", for each game and focus. |
| Ask your coach | "Ask your coach", "Session guide · local" (iPhone: "Session guide · on this iPhone"), "A focus for your next game.", "Ask about the session, review a moment, or find a drill to work on.", three suggested questions, the conversation (an answer links to the insights and moments it comes from), and "Ask about your session…". Answers are the local coach's fixed responses, filled in from the report, never generated. The conversation lasts while the game is open, across Overview and Coaching. |

The web's AI video coach (Analyze my game, and its chat) sends still frames and measurements to
an AI provider, so the iPhone, whose games never leave it, doesn't have it.
