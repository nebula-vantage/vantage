# Vantage iOS app

On-device (iPhone) version of Vantage. `VantageMobile/` is the SwiftUI app; the analysis
logic lives in the `VantageKit` Swift package, which has no UI and is testable on a Mac.
The Core ML model it bundles is exported by [`tools/coreml/`](../tools/coreml/README.md)
from weights trained in [`ml/`](../ml/README.md). The desktop pipeline in
[`pipeline/`](../pipeline/README.md) is the reference the Swift tracker is tested against.

```
ios/
├── VantageMobile.xcodeproj
├── Config/                   Signing.xcconfig (committed) + your Local.xcconfig (git-ignored)
├── VantageMobile/            App sources (folder-synced: new files build automatically)
│   ├── App/                  App entry point: signed out → Create account / Sign in, signed in → Games
│   ├── Account/              The local account (profile JSON + Keychain password hash)
│   ├── DesignSystem/         Theme tokens, formatting, shared components (wordmark, buttons, fields)
│   ├── Features/             Sign-in, Account, Games, Camera, Court marking, Game detail,
│   │                         Coaching, 3D replay (SceneKit)
│   ├── Library/              Saved runs on disk (Documents/Runs/<id>/)
│   ├── Playback/             Video player with detection/track overlay
│   └── Resources/Fonts/      Bricolage Grotesque, IBM Plex Sans/Mono (the web app's WOFF2 files)
├── VantageKit/               Swift package: UI-free logic, testable on the Mac
│   ├── Sources/VantageKit/       Detection records, Core ML detector, video analyzer,
│   │                             ball tracker + trajectory, playback timeline, stats,
│   │                             3D replay reconstruction, account validation, password
│   │                             hashing, sign-in throttle, the coach
│   ├── Sources/vantage-analyze/  Mac CLI running the same analysis on a video
│   └── Tests/                    Tracker, stats, coach and replay parity (vs Python),
│                                 behavior, timeline, accounts
└── scripts/run_on_iphone.sh  Build, sign, install, and launch on a connected iPhone
```

`artifacts/` (at the repository root) is not committed. The app bundles the fine-tuned
pickleball model, `artifacts/pickleball-v1-1280/VantageDetector.mlpackage`. On a fresh
clone, export it from the committed weights before building:

```sh
uv run python tools/coreml/export_model.py --weights ml/models/pickleball-v1.pt \
  --ball-confidence 0.20 --output artifacts/pickleball-v1-1280
```

On the held-out topcorner clip it tracks the ball in 61.6% of visible-ball frames at
96.2% precision on-device, versus 39.6% / 97.0% for the generic COCO model (details in
`ml/models/pickleball-v1.json` and `ml/README.md`). To compare against COCO, export
`yolo26n.pt` to `artifacts/yolo26n-1280` and run `vantage-analyze` with each package.

## iPhone app

The screens, words and design tokens match the web app; [`docs/app-experience.md`](../docs/app-experience.md)
is the shared spec. Current features:

- New users get a skippable three-step introduction with filming guidance, on-device privacy,
  and shortcuts to import a video or open the sample game. Replay it from Games → Help & privacy.
- A local account is optional and can be created from Account. The profile is
  stored in Application Support (left out of backups) and the PBKDF2-SHA256 password hash
  (600,000 iterations) in the Keychain (this device only). "Forgot password?" resets the account
  and keeps the games, or, on a shared iPhone and after a second confirmation, deletes them too.
- Account (your initials in the Games header) edits your name and email, changes your password,
  and signs out, back to Sign in with your email filled in.
- Five wrong passwords within five minutes, at sign-in or as the current password when changing
  it, lock both for a minute. The count is kept in memory, so relaunching clears it.
- You stay signed in until you sign out. A `signed-in` file next to the profile records it, and
  signing out deletes that file, which works even on a full disk. If it still can't be deleted,
  Account says "Couldn't sign out. Try again." rather than showing Sign in while the next launch
  would open Games.
- iOS can launch the app after a restart, before the first unlock, when the account file and the
  games can't be read yet. The app then shows its wordmark and a spinner instead of Create account,
  and reads them again once the iPhone is unlocked or the app becomes active.
- **Record a match** opens the rear camera. The full frame stays visible while the grid and live
  player/ball detections can be toggled independently. In landscape the shutter moves to the side;
  the video keeps the orientation it had when recording started. Review, share, retake or use the
  video for analysis. Unused takes and originals from cancelled or failed analyses are in
  Files → On My iPhone → Vantage → Recordings.
- Import from Photos or analyze a camera take on-device with progress and cancel. Keep Vantage open
  during analysis. **Mark court** lets you scrub to a clear frame or step to a neighboring one,
  then tap and drag the four outer corners, with zoom, pan and a magnifier. The app saves one
  calibration for a fixed camera angle and reopens the editor on the frame you used.
- Each analysis is saved as a run (`Documents/Runs/<id>/`: the copied video,
  `detections.jsonl`, `playback.bin`, `thumbnail.jpg`, `run.json`, and `stats.json` once the engine
  writes it).
  Games are listed on the Games screen, each with a cover from its video. Touch and hold a game
  for Delete (with a confirmation) and, in debug builds, Debug playback. Interrupted analyses are
  discarded on next launch.
- Tap a game to open its Game screen: the video with the detection overlays (tap to play or
  pause), then its stats, which read "—" until the engine has measured them. A button beside the
  playback speed hides or shows the boxes and the ball's trail, remembered across launches
  (`showsVideoOverlay` in the app's defaults).
- **Coaching**, beside Overview under a game's video, reviews the game's measurements as the web
  app's Coaching tab does: a focus (Consistency, Placement, Video review), the coaching note,
  session insights, moments to watch again (Play, or Review at 0:44, starts the video there), a
  practice plan whose checklist is saved on this iPhone for each game and focus
  (`coaching.plan.<game>.<focus>` in the app's defaults, removed with the game), and Ask your
  coach. It is the web's local coach (`pipeline/vantage/coaching.py`) ported to Swift as
  VantageKit's `Coach`: fixed responses and a small drill library filled in from `stats.json`, no
  model and no network, so nothing about the game leaves the iPhone. It needs the court marked.
  The web's AI video coach, which sends stills to an AI provider, isn't in the iPhone app.
- The sample game (Explore the sample game on Games, or Try the sample game at the end of the
  introduction) shows the web's synthetic game, with its coaching and 3D replay. It has no video, so
  its rallies, landing spots and coaching moments open the 3D replay at that moment. It ends with
  Games' capture card (Record a match, Import a video).
- **3D replay** (the 3D replay card on a Game screen, for the sample game and for every game whose
  court is marked) redraws the game on a 3D court, as the web's 3D replay does: the players where
  their feet were, the ball's flight with a fading trail and a shadow straight below it, and where
  it landed (a dot when in, a ring when out, paler close to a line, as Landing spots draws them).
  Play, pause, scrub (each rally is marked on the bar), skip between rallies, slow down to 0.25×,
  and follow a rally shot by shot. Angled, Overhead, Sideline and Camera (the recording camera's
  angle) views; drag to turn the court, pinch to zoom and drag with two fingers to move it. It's
  built on the iPhone from the game's saved analysis; nothing is uploaded. See [3D replay](#3d-replay).
- Debug playback (debug builds only: the ladybug button on a Game screen, or Debug playback in a
  game's menu) shows players (green), the tracked ball (yellow ring with track ID and confidence;
  orange dashed when interpolated), a 0.5 s trail of that one track, and paddles (cyan). Raw ball
  candidates can be shown from the overlay menu to judge the detector. Play/pause (or tap the
  video), scrub, step frame by frame, and slow down to 0.5× / 0.25×. The overlay toggles live in
  the toolbar menu; the share button exports `detections.jsonl`.

The overlay reads the player's current time every display frame and looks up the
analyzed frame by source timestamp, so boxes stay aligned when scrubbing or stepping.

### Import, recovery and sharing

Games opens without an account. Create an optional local account from Account if
you want a profile. Record with the existing camera flow or import from Photos
or Files. Imports preserve the original. Once the video is staged, work is
checkpointed: use **Pause and keep video** or **Resume analysis** after an
interruption, or **Restart analysis** to keep the input and discard derived
detections. Keep Vantage open during processing; this flow does not request
extended background execution.

Open a completed game and use **Share** (its own button in the game's toolbar) for an
annotated MP4 with optional sound or a stats image (a recap of what was measured). Estimated rallies and net crossings are not
official scores. See **Help & privacy** for support links and
[the public release checklist](../docs/app-store-release.md) for upload status.

### Ball tracking

`VantageKit/Sources/VantageKit/BallTracker.swift` is a port of the desktop
`pipeline/vantage/ball_tracker.py`: motion
prediction, speed gating, short-loss retention, turn fallback, stationary-clutter
release, static-clutter suppression (spots that keep producing detections, such
as leaves), and two-observation acquisition, all in capture-time seconds.
`BallTrajectory` ports the desktop interpolation of gaps up to 0.20 s within one
track (not its display-only smoothing or coasting). Interpolated positions are
never counted as detections.

The analysis tracks the ball as it goes (`PlaybackTrackBuilder`) and, when it finishes, saves
what the game screen's video draws as `playback.bin` (VantageKit's `PlaybackTrack`) from those
same frames, without reading `detections.jsonl` back: each frame's time, the player and paddle
boxes, the tracked ball and its gap-filled positions, in binary at Float32 precision. Opening a game reads that instead of decoding all of
`detections.jsonl` and tracking again. It's a cache: a game analyzed before it existed, or one
whose file is damaged or was made with other `BallTrackerConfig` values (the file carries a
fingerprint of them), is tracked from its raw detections when opened and the file is written
then, so runs analyzed before tracking existed are tracked too and tuning the tracker needs no
re-analysis. A change to what a track holds that its settings don't show (the tracker's or the
gap filling's code, the boxes kept, the layout) needs a new `PlaybackTrack.version`, so saved
tracks are rebuilt rather than shown beside stats measured with the new code: a test hashes the
tracks the parity fixtures give and fails, naming the new checksum, until the version goes up. Debug playback and the statistics read `detections.jsonl` itself. The analyzer
also tracks inline to store the tracked-frame count (`trackedBallFrames` in `run.json`; absent
on older runs, which show "ball seen").

**Parity with the desktop:** `tools/coreml/make_tracker_fixtures.py` feeds the raw ball
candidates of real on-device runs through the Python tracker and records each
frame's selection. The Swift tests replay the same candidates and require
identical boxes, confidences, track IDs, and interpolated frames. Current fixtures:

| Clip | Frames | Tracked | Interpolated | Tracks |
| --- | ---: | ---: | ---: | ---: |
| sideview | 606 | 604 | 1 | 1 |
| backcorner60fps | 456 | 122 | 18 | 16 |
| topcorner60fps | 1244 | 377 | 125 | 23 |

Static-clutter suppression removed leaf/debris tracking: frames tracked on objects
that never move fell from 350 to 4 (topcorner) and 51 to 17 (backcorner), and
track fragments from 56 to 23 and 22 to 16, with sideview unchanged.

All 2,306 frames match exactly; a test also fails if Swift defaults drift from
`pipeline/vantage/config.py`. Tracker parity is not detector parity: Core ML's square-letterboxed
input yields more ball candidates than the desktop's rectangular input, and the
remaining fragmentation (missed frames) reflects the generic COCO detector, not
the port. Track IDs are internal; the player shows a single "ball".

After court calibration, **Where players stood** shows a heatmap of detected player
positions and time in each zone by side. Individual player tracks and distances remain
future work. The app maps the trained model’s paddle class to its internal ID 38.

### Post-game statistics

`GameStats.compute(frames:calibration:)` turns a run's saved detections and the four court
corners the user marks into the desktop's stats.json: rallies, net-crossing shots, court-plane
ball speed, bounces with IN/OUT calls, coverage, and the same quality warnings. It ports the
desktop `court.py` (homography, who counts as a player), `ball_physics.py` (interpolation,
local polynomial smoothing, coasting, bounces, line calls) and `stats.py` (speeds, crossings,
rallies, aggregate), with `config.py`'s values in `StatsConfig`. Players are the people at or
above the player confidence standing on or near the court; phone detections carry no player
identities, so there are no per-player tracks or distances.

A steep corner or fence mount often cuts one outer corner off just past the edge of the video.
Court marking (`CourtMarkingView`) therefore draws the frame inside a dark border, 12% of its
shorter side wide, with the video's edge dashed and the line "A corner just out of view? Mark it
in the dark border, where its two lines would meet." under it: a corner can be placed, dragged
and magnified there. `CourtHomography` accepts corners up to that far outside the frame
(`StatsConfig.cornerMarginFraction`, config.py's `court.corner_margin_fraction`, 0.12 of the
shorter side), comparing them in float32 as the desktop's `compute_homography` does, so a court
the phone accepts is one the desktop accepts too.

The port reproduces the desktop's arithmetic: OpenCV's `getPerspectiveTransform` (float32
corners, fused multiply-adds in its LU) and convexity check, numpy's projection order, pairwise
sums and `searchsorted`, and CPython's `math.hypot` and compensated `sum`. Least-squares fits
(trajectory polynomials, bounce hinges) use Householder QR with an SVD of the triangular factor,
which matches numpy's `lstsq` to rounding rather than bit for bit.

**Parity with the desktop:** `tools/coreml/make_stats_fixtures.py` runs a real on-device
detections.jsonl and its corners through the desktop pipeline the way the phone does and records
the homography, per-frame trajectory, bounce candidates, speeds, and stats. The Swift tests
require every count, call, flag, frame index, and rally exactly, the homography within 1e-9
(it comes out bit-identical to OpenCV's), and positions and speeds within 1e-6 (measured
differences are below 1e-9). Current fixtures (all four outer corners in view):

| Clip | Frames | Ball observed | Bounces | Shots | Rallies | Avg speed |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| outdoor-webcam (60 fps) | 1151 | 468 | 7 (4 out) | 3 | 1 | 48.6 km/h |
| indoor-doubles (29.97 fps) | 900 | 170 | 4 (0 out) | 0 | 0 | 70.5 km/h |

### 3D replay

VantageKit builds the replay the web's `replay.js` draws, in the same shape (`MatchReplay`
decodes and encodes the web's replay JSON), so the two can be compared number for number:

- **The sample game** (`SampleReplay`) ports `replay.py`'s `demo_replay`: generated play that
  follows the sample stats' rallies, net crossings and landing spots, every shot clearing the net.
- **A game of your own** (`ReplayBuilder`) ports `build_replay` and runs when its replay opens,
  off the main thread, from what the game screen already has: the saved `PlaybackTrack` (people and
  the tracked ball, frame by frame), the marked court and `stats.json`. The four corners fix the
  camera's pose and lens; up to two players a side are followed by where their feet meet the
  court and smoothed; the ball's height comes from fitting gravity-only arcs to its tracked image
  positions, with landing spots pinning nearby arc ends and short gaps bridged by ballistic
  flight. The phone has no player tracker or paddle-hit events, so slots follow feet alone and
  there are no hits. Without a marked court there's no replay: the card appears once there is.
- `ReplayTimeline` answers what the screen asks at each moment, as `replay.js` does: where the
  ball and each player are, the trail behind the ball, the caption ("Bounce · In", "Over the
  net"), the rally and shot under way, and where the rally buttons jump.

The app draws it with SceneKit (`Features/Replay`): `ReplayStage` holds the scene and moves it to
a moment, `ReplayPlayer` is the clock (a display link that ticks only while it plays), and the
views are orbits around the court (`ReplayView3D`), framed for a phone held upright. Colours come
from the theme in both appearances (`ReplayPalette`).

**Parity with the desktop:** `SampleReplayParityTests` and `ReplayBuilderParityTests` rebuild the
replays Python gives for the same inputs and compare every player sample, flight piece and event,
to the precision the JSON is written with. Regenerate the fixtures after changing either side:

```sh
uv run python tools/coreml/make_sample_replay_fixture.py   # Fixtures/replay-sample.json
uv run python tools/coreml/make_replay_fixtures.py <detections.jsonl> \
  ios/VantageKit/Tests/VantageKitTests/Fixtures/replay-<name>.json --corners <x,y> <x,y> <x,y> <x,y>
```

The game fixtures are the stats fixtures' outdoor-webcam and indoor-doubles clips and a portrait
game analyzed by the app (their exact commands are at the top of `make_replay_fixtures.py`).
`test_make_sample_replay_fixture.py` fails while the sample fixture differs from what
`demo_replay` gives, so a change on the Python side is regenerated, and then ported, before it
lands.

### Run on your iPhone (free Apple ID, no paid developer program)

First time only:

1. Use Xcode 27.1, the version in `.xcode-version` (CI builds with it too). In Xcode →
   Settings → Accounts, add your Apple ID (a free Personal Team is fine).
2. Set up signing. Copy `ios/Config/Local.xcconfig.example` to `ios/Config/Local.xcconfig`
   (git-ignored) and fill in your team ID and a bundle ID suffix such as `.yourname`.
   Bundle IDs are unique across Apple, so each person's team needs its own. To find your
   team ID: in Xcode → Settings → Accounts → your team → **Manage Certificates…**, add an
   **Apple Development** certificate if there isn't one, then run
   `security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject`.
   Your team ID is the `OU=` value (with more than one certificate, match yours:
   `-c "Apple Development: you@example.com"`). Don't set the team in the target's Signing &
   Capabilities tab: that writes it into the shared project file (`scripts/test.sh` fails
   if a team or bundle ID appears there).
   If you already installed the app as `com.vantage.detectorprototype`, leave the suffix
   empty to keep that install and its saved runs.
3. Connect the iPhone by USB, unlock it, and tap **Trust This Computer**.
   Enable **Developer Mode** (Settings → Privacy & Security) if prompted.

Then, from the repository root:

```sh
ios/scripts/run_on_iphone.sh            # auto-detects the paired iPhone
ios/scripts/run_on_iphone.sh <UDID>     # or pick one: xcrun devicectl list devices
```

After the first install, on the iPhone open Settings → General →
**VPN & Device Management** → *Apple Development: your email* → **Trust**, then run
the script again.

For beta distribution from the paid team, see [TestFlight from GitHub Actions](TestFlight.md).

Free-team limitations: the install expires after **7 days** (rerun the script),
at most 3 sideloaded apps per device, and no TestFlight/push/iCloud capabilities.
Core ML, AVFoundation, and file import all work.

The script puts DerivedData in `~/Library/Developer/Xcode/DerivedData/`.
Building inside this iCloud-synced `~/Documents` tree makes codesign fail with
*"resource fork, Finder information, or similar detritus not allowed"*.

Wireless deploys: after one USB session, enable *Connect via network* in
Xcode → Window → Devices and Simulators.

The app's Documents folder is visible in the Files app (On My iPhone → Vantage).
To copy outputs to the Mac:

```sh
xcrun devicectl device copy from --device <UDID> --domain-type appDataContainer \
  --domain-identifier <your bundle ID> --source Documents --destination ./phone-out
```

### Simulator / unsigned build

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project ios/VantageMobile.xcodeproj -scheme VantageMobile \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath ~/Library/Developer/Xcode/DerivedData/VantageMobile-sim \
  CODE_SIGNING_ALLOWED=NO build
```

Core ML runs on CPU in the simulator, so timings there are not representative: a 1080p frame
takes several times as long as on a Mac's Neural Engine. Requesting `.all` doesn't bring in the
Mac's GPU there; the Simulator's Core ML has no GPU engine, and `.all` falls back to a slower CPU
path, three times slower again (209 ms a frame against 67 ms on a 10 s clip), so the app asks for
`.cpuAndNeuralEngine` everywhere.
Debug builds accept launch arguments for screenshot checks without UI interaction. Each fires at
most once per launch, so signing out and back in during a check doesn't trigger it again, and
none of them exist in Release builds:

| Argument | Effect |
| --- | --- |
| `-resetAccount` | Remove the local account and open as a guest |
| `-resetOnboarding` | Reset the introduction for the next guest launch, including on an existing installation |
| `-seedSignedOut` | An account for Alex Rivera (alex@example.com, password `pickleball`), signed out: Sign in |
| `-seedSignedIn` | The same account, signed in: Games |
| `-email <value>` | Fill in Sign in's email field (`-email alex@ -password pickleball -submitForm` shows the email error) |
| `-password <value>` | Fill in Sign in's password field |
| `-submitForm` | Submit whichever sign-in screen is showing (`-resetAccount -submitForm` shows Create account's errors, `-seedSignedOut -password nope1234 -submitForm` the sign-in error) |
| `-forgotPassword` | Open Sign in's reset confirmation |
| `-openAccount` | Open the Account sheet from Games |
| `-scrollToBottom` | Open the sign-in screens, Games and Account scrolled to the end, each the first time it's shown |
| `-openLatestGame` / `-openLatestRun` | Open the newest game / its debug playback |
| `-openSample` | Open the sample game |
| `-openCoaching` | Open the first game screen shown on Coaching (`-openSample -openCoaching` for the sample's) |
| `-seek <seconds>` | Start debug playback at a time |
| `-openSampleGame` / `-openSampleReplay` / `-openLatestReplay` | Open the sample game / its 3D replay / the newest game's 3D replay |
| `-replayView <view>`, `-replaySeek <seconds>`, `-replaySpeed <rate>`, `-replayPlay` | Open a 3D replay in a view (`angled`, `overhead`, `sideline` or `original`), at a time and speed, playing |
| `-holdAfterAnalysis` | Hold the next import at 100% for 4 s after its analysis, ignoring Cancel as slow work would, to check that Cancel then still discards the game |

For example: `xcrun simctl launch <sim> <your bundle ID> -seedSignedIn -openLatestRun -seek 3.06`.

Debug builds also log, at launch, the font each bundled face name opens and its variation axes,
so a face falling back to the system font shows up:
`xcrun simctl spawn <sim> log show --last 5m --predicate 'subsystem == "Vantage" AND category == "Fonts"'`.

### Usage reporting

`UsageReporter` sends anonymous usage events to the team's rollout dashboard
([`dashboard/`](../dashboard/README.md), live at https://vantage-rollout.fly.dev), so we can see
how a TestFlight rollout is going: installs, weekly active phones, retention by install week,
how far people get, and which features they use. Each install is a random ID made on its first
launch. It never sends a name, email, password, video, game name or stats; a failure sends only
its kind, never its message.

Every event other than the app opening and closing counts as a feature on the dashboard's
Features tab, so a new event shows up there by itself.

| Event | When |
| --- | --- |
| `first_open` | The first event an install sends |
| `session_start` | The app comes to the front for the first time, or after 30 minutes away (`signed_in`: yes or no) |
| `app_backgrounded` | The app goes to the background, with how long it was in front (a session's add up to its length) |
| `account_created` / `signed_in` / `signed_out` | Create account, Sign in, or Sign out succeeds |
| `forgot_password_opened` / `account_reset` | Forgot password? is tapped / the account is reset |
| `account_opened` / `profile_updated` / `password_changed` | The Account sheet opens / a name, email or password change is saved |
| `import_opened` | Photos opens to add a game (from Games or the sample game) |
| `game_import_started` | A video is picked |
| `recording_opened` / `recording_started` | The Camera screen opens / the camera starts capturing a take |
| `recording_saved` / `recording_discarded` | Use Video adds a take for analysis (with its duration when available) / Delete and retake deletes it |
| `live_overlay_toggled` | Live tracking is turned on or off (`shown`) |
| `analysis_completed` / `analysis_failed` / `analysis_cancelled` | An import ends: with the analysis time, the video's length and whether the court was marked, or the kind of failure |
| `court_marking_opened` / `court_marked` / `court_marking_skipped` | Court marking opens / its corners are saved / Skip or Cancel |
| `game_opened` / `sample_game_opened` | A game's screen opens |
| `video_played` / `video_scrubbed` | Play is pressed on a game's video / the scrubber is let go |
| `playback_speed_changed` / `overlay_toggled` | Another speed is picked (`rate`) / boxes and ball trail go on or off (`shown`) |
| `rally_watched` | A rally is tapped to watch it |
| `player_switched` | You or Opponent is picked (`side`) |
| `landing_filter_changed` / `landing_spot_selected` / `landing_spot_watched` | A landing-spot filter (`filter`), a spot, or its Watch button |
| `replay_opened` / `replay_played` / `replay_view_changed` | A 3D replay opens (`game`: `sample` or `own`) / Play is pressed in it / another camera view is picked (`view`) |
| `game_renamed` / `game_deleted` | A game is renamed or deleted (from Games or the game's menu) |

The dashboard counts a photo import or a saved recording as adding one game. Share video isn't
counted because the system share link doesn't report whether it was used.

Release builds send to `VANTAGE_USAGE_HOST` (set to the dashboard in `Config/Signing.xcconfig`)
with `VANTAGE_USAGE_KEY` from the build Mac's `Local.xcconfig` or the GitHub
`testflight` environment secret. Without the key, a build reports nothing. Debug builds never report there, and
the dashboard drops any `debug` or `simulator` event that arrives anyway. On a phone, reporting
stops once Share anonymous usage is turned off in Account. Events wait in
`Application Support/usage-queue.json` and go in batches of up to 50: at launch, every minute
while the app is open, and as it goes to the background.

To try it locally, run the dashboard on your Mac (`dashboard/README.md`) and point a Debug build
at it with the `VANTAGE_USAGE_URL` and `VANTAGE_USAGE_KEY` environment variables
(`SIMCTL_CHILD_VANTAGE_USAGE_URL=http://127.0.0.1:8080/api/ingest
SIMCTL_CHILD_VANTAGE_USAGE_KEY=local xcrun simctl launch …`). It keeps only TestFlight and App
Store events, so a Debug build's show up as `ignored` in its answers.

To add an event for a new feature, call `UsageReporter.shared.track("recording_saved",
duration: seconds)` where it happens: a snake_case name, and only plain words in `props`. Give it
a label in `dashboard/public/format.js`.

### Tests and Mac tools

```sh
scripts/test.sh    # every suite: VantageKit swift tests + all Python tests
```

`swift test` needs a scratch path outside `~/Documents` (the script sets it): the
test bundle is codesigned, which fails on iCloud-synced files.

Run the exact on-device analysis on the Mac (same model, preprocessing, tracker):

```sh
cd ios/VantageKit
swift run -c release --scratch-path ~/Library/Caches/VantageKit-build vantage-analyze \
  ../../artifacts/yolo26n-1280/VantageDetector.mlpackage ../../assets/sideview.MOV /tmp/sideview.jsonl
```

`--compute-units all` (or `cpuAndGPU`, `cpuOnly`) before the model runs it where else Core ML may;
the default is the app's `.cpuAndNeuralEngine`. On an M-series Mac, `all` gives identical
detections at the same speed (it places the model on the Neural Engine too); `cpuAndGPU` changes
them, as GPU arithmetic differs.

Regenerate tracker parity fixtures after changing either tracker (from the repository root):

```sh
uv run python tools/coreml/make_tracker_fixtures.py /tmp/sideview.jsonl \
  ios/VantageKit/Tests/VantageKitTests/Fixtures/tracker-sideview.json
```

Regenerate the statistics parity fixtures after changing the statistics on either side. The
clips are `outdoor_webcam_iynbd_1500_long_high_baseline.mp4` and
`indoor_doubles_fwuks_0500_long_mid_baseline.mp4` from the arnav-pickleball evaluation set
(`ml/external/eval/arnav-pickleball/clips`), analyzed with
`artifacts/pickleball-v1-1280/VantageDetector.mlpackage`; corners are near-left, near-right,
far-right, far-left in video pixels:

```sh
uv run python tools/coreml/make_stats_fixtures.py /tmp/outdoor_webcam.jsonl \
  ios/VantageKit/Tests/VantageKitTests/Fixtures/stats-outdoor-webcam.json \
  --corners 435,712 1482,712 1244,323 676,324
uv run python tools/coreml/make_stats_fixtures.py /tmp/indoor_doubles.jsonl \
  ios/VantageKit/Tests/VantageKitTests/Fixtures/stats-indoor-doubles.json \
  --corners 43,914 1904,905 1148,526 766,526
```

Regenerate the coaching parity fixture after changing the coach (`pipeline/vantage/coaching.py`),
the sample game or the statistics fixtures. `CoachingParityTests` then requires the Swift coach
to write the same reports and answers word for word, and `test_make_coaching_fixtures.py` fails
while the committed fixture is out of date:

```sh
uv run python tools/coreml/make_coaching_fixtures.py
```

### Detector details

Any Ultralytics YOLO export works: the detector reads the model's `names` metadata and
maps classes to canonical IDs by name (`person`/`player` -> 0, `sports ball`/`ball`/
`pickleball` -> 32, `tennis racket`/`paddle` -> 38; see `DetectionClass`). The generic
COCO model and a fine-tuned player/ball/paddle model (see [`ml/README.md`](../ml/README.md)) both produce
the same detections.jsonl IDs. A model without a ball class is rejected.

The detector explicitly letterboxes with 114-valued padding, then calls Vision
with an already-square input to avoid an additional crop. Each frame is rendered
into a recycled IOSurface-backed pixel buffer in the model's own BGRA format (a
`CVPixelBufferPool`, sRGB as before, so the pixels and detections are unchanged),
and the output tensor is read straight from memory, following its strides, rather
than one boxed number at a time. It requests CPU and
Neural Engine execution; actual operation placement remains Core ML's decision.
Video processing runs on a separate actor, writes JSONL incrementally, and does
not drop source frames to keep up with playback.

On a 10 s 1080p clip (medians of three runs) this cut the Mac's peak resident memory from
1.2 GB (0.4 to 1.7 GB from run to run) to 110 MB, its peak footprint from 124 to 96 MB and the
time per frame from 9.8 to 6.3 ms; in the Simulator a frame takes 56 to 60 ms instead of 66.5.
Detections are identical (every box and confidence, on three clips and in the Simulator). A
`.workingColorSpace: NSNull()` context would resample in gamma space instead and
change the detections (337 of 600 frames), for no gain.

Exported records contain source presentation timestamps, oriented image
dimensions, detector latency, class IDs, confidence, and boxes in
top-left-origin source pixels. Source timestamps handle variable frame timing;
edited slow-motion playback timing still requires capture metadata before it can
represent physical speed.

## Next steps

1. Add individual player tracking, with fixture comparisons against Python like the ball tracker.
2. Benchmark sustained processing, memory, and thermals on iPhone 17 Pro;
   evaluate smaller inputs, crop-assisted detection, and live capture.

References: [Apple Vision requests](https://developer.apple.com/documentation/vision/vncoremlrequest),
[raw model observations](https://developer.apple.com/documentation/vision/vncoremlfeaturevalueobservation).

### Local ChatGPT coach demo

A Debug simulator build can use the Mac’s Vantage session coach, which answers through the ChatGPT plan that the Mac’s Codex CLI is signed in with. No API key is needed, and the demo never uses one. Sign in once on the Mac with `codex login` and choose **Sign in with ChatGPT**. `codex login status` must then print `Logged in using ChatGPT`. The sign-in stays in Codex. Neither the app nor the helper stores it, and an API-key login is refused.

Build the Debug app for the simulator and install it. The `.coachdemo` suffix installs it beside the regular app as `com.vantage.detectorprototype.coachdemo`, and the display name tells the two icons apart:

```sh
xcodebuild -project ios/VantageMobile.xcodeproj -scheme VantageMobile -configuration Debug \
  -destination 'platform=iOS Simulator,id=<device-udid>' \
  -derivedDataPath ~/Library/Developer/Xcode/DerivedData/VantageCoachDemo \
  VANTAGE_BUNDLE_ID_SUFFIX=.coachdemo INFOPLIST_KEY_CFBundleDisplayName="Vantage Coach Demo" build
xcrun simctl install <device-udid> \
  ~/Library/Developer/Xcode/DerivedData/VantageCoachDemo/Build/Products/Debug-iphonesimulator/VantageMobile.app
```

Then start the helper from the repository root. Installing the app again moves its data, so restart the helper after each install:

```sh
uv run python ios/scripts/demo_coach.py \
  "$(xcrun simctl get_app_container <device-udid> com.vantage.detectorprototype.coachdemo data)"
```

The helper stops with an error if Codex is not signed in with ChatGPT. Set `VANTAGE_CHAT_CODEX_MODEL` to choose a model; by default Codex uses its default model for your plan.

Open **Games → Sample game → Coaching → Use ChatGPT for this demo**, then ask a question. The simulator sends game statistics and the question to a disposable, authenticated workspace on loopback. The Mac sends the question and a measurement summary to ChatGPT through `codex exec`, with Codex’s shell, web search, plugin, app, skill, and sub-agent tools turned off, no MCP servers, and a read-only sandbox in an empty temporary folder. An answer from a run that used any tool is discarded. No video or still frames are sent by this mode. Each answer counts toward the plan’s Codex usage limits. Answers from the plan are labelled **ChatGPT plan · Codex**. When Codex is signed out, reaches its usage limit, takes longer than 45 seconds, or the helper is offline, the answer comes from the on-device guide and is labelled **Session guide · ChatGPT unavailable**. Stop the helper after the demo. Stopping it with Ctrl-C or SIGTERM removes the demo setting, so the app goes back to the offline session guide. The regular app’s session guide works offline.
