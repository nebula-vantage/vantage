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
│   ├── App/                  App entry point: fresh install opens Games; optional local sign-in
│   ├── Account/              The local account (profile JSON + Keychain password hash)
│   ├── DesignSystem/         Theme tokens, formatting, shared components (wordmark, buttons, fields)
│   ├── Features/             Sign-in screens, Account, Games, Game detail
│   ├── Library/              Saved runs on disk (Documents/Runs/<id>/)
│   ├── Playback/             Video player with detection/track overlay
│   └── Resources/Fonts/      Bricolage Grotesque, IBM Plex Sans/Mono (the web app's WOFF2 files)
├── VantageKit/               Swift package: UI-free logic, testable on the Mac
│   ├── Sources/VantageKit/       Detection records, Core ML detector, video analyzer,
│   │                             ball tracker + trajectory, playback timeline, account
│   │                             validation, password hashing, sign-in throttle
│   ├── Sources/vantage-analyze/  Mac CLI running the same analysis on a video
│   └── Tests/                    Tracker parity (vs Python), behavior, timeline, accounts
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

- Games opens without an account on a fresh install. Create an optional local account from Account. If you explicitly sign out, Sign in protects access to that local library in Vantage. The profile is
  stored in Application Support (left out of backups) and the PBKDF2-SHA256 password hash
  (600,000 iterations) in the Keychain (this device only). "Forgot password?" resets the account
  and keeps the games.
- Account (your initials in the Games header) edits your name and email, changes your password,
  and signs out, back to Sign in with your email filled in.
- Five wrong passwords within five minutes, at sign-in or as the current password when changing
  it, lock both for a minute. The count is kept in memory, so relaunching clears it.
- You stay signed in until you sign out. A `signed-in` file next to the profile records it, and
  signing out deletes that file, which works even on a full disk. If it still can't be deleted,
  Account says "Couldn't sign out. Try again." rather than showing Sign in while the next launch
  would open Games.
- iOS can launch the app after a restart, before the first unlock, when the account file and the
  games can't be read yet. The app then shows its wordmark and a spinner until protected data is available,
  and reads them again once the iPhone is unlocked or the app becomes active.
- Import a video from Photos and analyze every frame with progress, Pause/Resume, Restart,
  and a separately confirmed Discard. Once the copy is saved, analysis is checkpointed and
  requests supported background execution (iOS 26+ continued processing; deferred fallback).
  iOS controls runtime; an expired or interrupted job keeps its video and committed detections.
- Each analysis is saved as a run (`Documents/Runs/<id>/`: the copied video,
  `detections.jsonl`, `thumbnail.jpg`, `run.json`, and `stats.json` once the engine writes it).
  Games are listed on the Games screen, each with a cover from its video. Touch and hold a game
  for Delete (with a confirmation) and, in debug builds, Debug playback. Pending jobs have an
  `analysis-job.json` marker and are retained/recovered on launch, not deleted as incomplete runs.
- **Record & track · experimental** opens a rear-camera recorder with optional microphone audio,
  a sampled player/paddle/ball overlay (up to 10fps), and a live-detection toggle. The full movie
  is recorded independently, then analyzed frame-by-frame after Finish & analyze. Live samples
  are not written as complete match detections/statistics. Camera recording stops when leaving
  the app; completed recordings are kept for analysis.
- Tap a game to open its Game screen: the video with the detection overlays (tap to play or
  pause), then its stats. Choose **Mark court & calculate stats**, tap near-left, near-right,
  far-right, far-left outer corners, and calculate. This works on new imports and existing games
  without rerunning detection. **Adjust court & recalculate** reuses the saved corners and raw
  detections. Stats are saved on the iPhone as `stats.json`; court corners as `calibration.json`.
- Match-level estimated shots (observed net crossings), inactivity/loss-based rallies, average
  and longest rally, projected speed, and bounce candidates populate the game screen. Missing
  evidence remains explicitly unavailable; per-player stats remain "—". Bounce markers are
  heuristic floor projections, not verified line calls. Use fixed-camera pickleball footage
  with all four corners visible; edited slow-motion timing is not corrected for physical speed.
- Debug playback (debug builds only: the ladybug button on a Game screen, or Debug playback in a
  game's menu) shows players (green), the tracked ball (yellow ring with track ID and confidence;
  orange dashed when interpolated), a 0.5 s trail of that one track, and paddles (cyan). Raw ball
  candidates can be shown from the overlay menu to judge the detector. Play/pause (or tap the
  video), scrub, step frame by frame, and slow down to 0.5× / 0.25×. The overlay toggles live in
  the toolbar menu; the share button exports `detections.jsonl`.

The overlay reads the player's current time every display frame and looks up the
analyzed frame by source timestamp, so boxes stay aligned when scrubbing or stepping.

### Background analysis and recovery

`Config/AppInfo.plist` declares `processing` and the permitted background identifiers;
it is merged with generated app metadata in both build configurations. There are no fake
audio/location modes and no background GPU entitlement.

- **iOS 26+:** a user-initiated `BGContinuedProcessingTaskRequest` asks to continue immediately.
  It reports progress to the system. If unavailable, analysis continues in the foreground and
  uses checkpoint/deferred fallback; the request is not a promise of unlimited runtime.
- **iOS 18–25 / fallback:** a short UIKit lease saves current work; `BGProcessingTask` requests
  discretionary later time. The OS may defer/decline it, especially with Background App Refresh
  off. The foreground Resume button remains available.
- Background-safe analysis uses **CPU-only Core ML and software Core Image preprocessing**.
  This avoids GPU access without an entitlement but can be substantially slower than the old
  foreground CPU/Neural Engine path. Physical-device throughput/accuracy still needs checking.
- `detections.jsonl.partial` stores newline-committed raw observations. A separate
  `detections.jsonl.checkpoint.json` fingerprints the model, source bytes and source file attributes. Resume
  replays saved detections through the tracker, seeks the original video, and performs inference
  only on new frames; duplicate seek-boundary frames are skipped. A torn final append is trimmed;
  malformed committed records fail visibly instead of being skipped.
- On upgrade, an older interrupted run containing `video.mov`/`video.mp4`/`video.m4v` but no job
  marker is migrated to a manually resumable job. Its video is not deleted; untrusted legacy
  detections are recomputed. Ambiguous/unreadable legacy inputs are kept for inspection.
- Only EOF publishes `detections.jsonl`; only a completed `run.json` adds the library game.
  If metadata publication is interrupted, completed detections can be reused without inference.
- New job/video/journal files use protection until first unlock after reboot, allowing processing
  after screen lock but not before that first unlock. Original input files are retained on pause,
  expiration, inference failure and relaunch. Restart removes only derived detections; Discard
  explicitly removes the saved input too.
- Continued-task expiration can also mean cancellation through the system UI. Since iOS does not
  distinguish the reason here, this requires manual Resume and does not silently requeue it.
- User force-quit stops execution. Jobs recover on next launch; no app can promise uninterrupted
  processing through a user force-quit, system termination, reboot, resource exhaustion or loss
  of protected-data access. The initial Photos/iCloud transfer must finish before the source is
  durable; an interrupted transfer must be selected again.

The CLI's default fresh analysis still removes incomplete derived output on cancellation.
`VideoAnalyzer.analyze(... resume: true, backgroundSafe: true)` enables the app behavior.
Checkpoint tests use a real generated video and a deterministic injected detector, not a claim
that physical-device OS scheduling or camera hardware has been tested.

### Experimental live recording

Use **Games → Record & track · experimental**. Prefer landscape, fixed framing and good light;
rotation is frozen for a take. Preview and detections use the same connection rotation and
aspect-fit geometry. Stale overlays expire after 0.6s. Preview detections are approximate and
lag the live picture; they do not establish shots, rallies, identities, or per-player distances.

`AVCaptureMovieFileOutput` records the complete 720p movie (and microphone audio when permitted),
with periodic movie fragments to improve recovery odds. This initial prototype prioritizes
bounded compute; it is not 4K/60fps dataset capture. Use the system Camera app and import an
original high-resolution recording when that quality is needed for model evaluation.
A separate video-data output feeds Core ML with **at most one inference in flight**; busy/extra
frames are skipped rather than queued. Full recording is prioritized; serious/critical thermal
state pauses live inference. The detector's foreground compute path may use the Neural Engine;
complete saved-video processing uses the background-safe CPU path described above.

Camera access is required; microphone denial permits silent video. Unsupported multi-output
camera configurations and interruptions produce visible errors. On background/interrupt,
recording stops and finalizes under a short save lease; no background camera support is claimed.
Completed clips are saved under `Documents/Captures/<id>/recording.mov` with a `ready` marker
before handoff. If interrupted after finalization, a later foreground launch can recover a ready
capture. A force-kill during recording may leave an unfinalized movie; partial files are kept,
not falsely published as complete recordings. OS/hardware recording errors may still make a
partial movie unusable.

The experimental screen needs a **physical iPhone**. Simulator compilation/permission/error
paths do not validate actual recording, audio/video alignment, lens rotation, thermals or live
latency. Debug UI hook: `-openRecorder` (alongside a simulator-only signed-in seed if needed).

#### Device acceptance checklist

1. Import a long video; wait for copying to finish. Background/lock the phone and check continued
   task progress. Return and confirm unique, increasing saved timestamps and one completed game.
2. Pause manually, force-quit, reopen: Resume must remain manual and retain the source. Resume
   should reuse committed detections. Restart must keep the video. Discard must confirm deletion.
3. Cancel the system continued-task UI: it must stop without automatically starting again.
4. Test denied Background App Refresh, Low Power Mode, legacy iOS, low storage and expiration;
   confirm truthful paused/fallback UI and intact inputs. Test first unlock after reboot.
5. Record landscape and portrait takes; compare preview, movie orientation, offline overlays and
   source timestamps. Try microphone denial, an incoming call, locking/backgrounding mid-take,
   rapid Start/Finish, closing preview, and relaunch recovery of a finalized capture.
6. Profile full-length recording with live inference on/off, checking heat, frame drops, audio
   and final offline analysis. Live 10fps output must never masquerade as every recorded frame.

### Ball tracking

`VantageKit/Sources/VantageKit/BallTracker.swift` is a port of the desktop
`pipeline/vantage/ball_tracker.py`: motion
prediction, speed gating, short-loss retention, turn fallback, stationary-clutter
release, static-clutter suppression (spots that keep producing detections, such
as leaves), and two-observation acquisition, all in capture-time seconds.
`BallTrajectory` ports the desktop interpolation of gaps up to 0.20 s within one
track (not its display-only smoothing or coasting). Interpolated positions are
never counted as detections.

Tracking runs from the saved raw detections when a run is opened, so runs analyzed
before tracking existed are tracked too, and tuning `BallTrackerConfig` needs no
re-analysis. The analyzer also tracks inline to store the tracked-frame count
(`trackedBallFrames` in `run.json`; absent on older runs, which show "ball seen").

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

`MatchStatsEngine.swift` ports court projection, local quadratic trajectory smoothing,
observed-support speed and crossing calculations, rally segmentation, and raw-observation
hinge bounce fits from the desktop. It does not use display-only coasting or calculate player
motion. Source timestamps are retained; duration is timestamp span plus median frame spacing,
so variable-rate video is not treated as constant-rate capture. Desktop parity fixtures cover
three real detector inputs and synthetic play/gaps/paddle contacts. Their arbitrary calibration
is for numerical parity, not a ground-truth accuracy claim. Regenerate them with:

```sh
uv run python tools/coreml/make_stats_fixtures.py
```

Not yet included: player track IDs/identity, per-player metrics, or density heatmaps.
Paddle quality remains bounded by the training labels' tennis-racket proxy.

### App Store candidate

See [the public release runbook](../docs/app-store-release.md) for build 1.0.0 (5), listing materials and release blockers. The build was uploaded to App Store Connect, but has not been submitted for App Review.

### Beta candidate (historical)

The historical iPhone beta included recording/live feedback,
Photos/Files imports, privacy, Release archive preparation, physical-device acceptance
and TestFlight blockers. Build 0.3.0 (2) is a local candidate, not a published beta.
Audio-assisted hit detection is separate research, not an enabled beta feature.

### Share a game (build 0.3.0 (3) and later)

Open a completed game and tap **Share game** (also available in tracking replay).
**Video** exports a new annotated MP4, with toggles for ball/trail, player boxes,
paddles, and original audio. Turning audio off removes the audio track. The
original can also be shared directly. Exports use the saved analysis rather than
sampled live preview; observed positions are yellow and interpolated gaps use
dashed orange. Keep Vantage open while preparing a long video. Cancel discards
the incomplete export, not the source.

**Stats image** previews a wide branded card, a 1080 × 1920 story image, or a
transparent PNG sticker. It can be shared via the iOS share sheet, copied, or
saved to Photos (add-only permission). It excludes the video, account information
and clip name. Without supported estimates, it shows the clip summary only.
Rally and net-crossing counts are estimates, not measured paddle contacts or scores.
Exports are generated locally and kept as temporary share copies.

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

Core ML runs on CPU in the simulator, so timings there are not representative.
Debug builds accept launch arguments for screenshot checks without UI interaction. Each fires at
most once per launch, so signing out and back in during a check doesn't trigger it again, and
none of them exist in Release builds:

| Argument | Effect |
| --- | --- |
| `-resetAccount` | Remove the optional local account and open Games |
| `-seedSignedOut` | An account for Alex Rivera (alex@example.com, password `pickleball`), signed out: Sign in |
| `-seedSignedIn` | The same account, signed in: Games |
| `-email <value>` | Fill in Sign in's email field (`-email alex@ -password pickleball -submitForm` shows the email error) |
| `-password <value>` | Fill in Sign in's password field |
| `-submitForm` | Submit whichever sign-in screen is showing (`-seedSignedOut -password nope1234 -submitForm` shows the sign-in error) |
| `-forgotPassword` | Open Sign in's reset confirmation |
| `-openAccount` | Open the Account sheet from Games |
| `-scrollToBottom` | Open the sign-in screens, Games and Account scrolled to the end, each the first time it's shown |
| `-openLatestGame` / `-openLatestRun` | Open the newest game / its debug playback |
| `-seek <seconds>` | Start debug playback at a time |

For example: `xcrun simctl launch <sim> <your bundle ID> -seedSignedIn -openLatestRun -seek 3.06`.

Debug builds also log, at launch, the font each bundled face name opens and its variation axes,
so a face falling back to the system font shows up:
`xcrun simctl spawn <sim> log show --last 5m --predicate 'subsystem == "Vantage" AND category == "Fonts"'`.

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

Regenerate tracker parity fixtures after changing either tracker (from the repository root):

```sh
uv run python tools/coreml/make_tracker_fixtures.py /tmp/sideview.jsonl \
  ios/VantageKit/Tests/VantageKitTests/Fixtures/tracker-sideview.json
```

### Detector details

Any Ultralytics YOLO export works: the detector reads the model's `names` metadata and
maps classes to canonical IDs by name (`person`/`player` -> 0, `sports ball`/`ball`/
`pickleball` -> 32, `tennis racket`/`paddle` -> 38; see `DetectionClass`). The generic
COCO model and a fine-tuned player/ball/paddle model (see [`ml/README.md`](../ml/README.md)) both produce
the same detections.jsonl IDs. A model without a ball class is rejected.

The detector explicitly letterboxes with 114-valued padding, then calls Vision
with an already-square input to avoid an additional crop. It requests CPU and
Neural Engine execution; actual operation placement remains Core ML's decision.
Video processing runs on a separate actor, writes JSONL incrementally, and does
not drop source frames to keep up with playback.

Exported records contain source presentation timestamps, oriented image
dimensions, detector latency, class IDs, confidence, and boxes in
top-left-origin source pixels. Source timestamps handle variable frame timing;
edited slow-motion playback timing still requires capture metadata before it can
represent physical speed.

## Next steps

1. Player tracking (ByteTrack port or per-court-quadrant identity), with fixture
   comparisons against Python like the ball tracker.
2. Validate the on-device match statistics against manually reviewed footage; add heatmaps.
3. Expand held-out evaluation and improve the existing pickleball detector.
4. Benchmark sustained processing, memory, and thermals on iPhone 17 Pro;
   evaluate smaller inputs, crop-assisted detection, and live capture.

References: [Apple Vision requests](https://developer.apple.com/documentation/vision/vncoremlrequest),
[raw model observations](https://developer.apple.com/documentation/vision/vncoremlfeaturevalueobservation).
