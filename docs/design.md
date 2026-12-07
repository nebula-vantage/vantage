# Vantage software design

Both apps start with a pickleball recording from one stationary camera. The iPhone processes the recording where the player keeps it. Both apps use four court corners to estimate match statistics. The desktop app also serves replay and coaching from a local Python server; the iPhone runs the same local coach on the device. Each keeps its own account and library. A player can wait until after play to analyze a match with the phone on a charger. [Requirements](requirements.md) · [Shared app experience](app-experience.md) · [iPhone recording and court marking concepts](camera-redesign/README.md)

```mermaid
flowchart TD
    weights["Fine-tuned pickleball-v1 weights"]
    weights --> export["Export FP16 Core ML model"]
    export --> ios["iPhone detector and ball tracker"]
    photo["Video selected from Photos"] --> ios
    camera["Rear camera with optional live detections"] --> take["Review and keep the take"] --> ios
    ios --> run["Local video, detections and run metadata"]
    run --> overlay["Timestamped playback overlay"]
    run --> court["Player marks four court corners on iPhone"]
    court --> stats["On-device rally, landing and positioning estimates"]

    clip["Video selected in browser"] --> job["Local Python server prepares video"]
    job --> corners["Player marks four court corners"]
    corners --> engine["Python detection, tracking and court projection"]
    weights --> engine
    engine --> library["Completed game on the host computer"]
    library --> review["Overview, estimated 3D replay and local coaching"]
    library --> evidence["User requests an AI video review"]
    evidence --> provider["Selected still frames and measurements to provider"]
```

## On-device analysis

1. The player can import from Photos or keep a take recorded in the rear-camera view. Both paths pass a local movie to the importer for post-game analysis. [Capture and take review](../ios/VantageMobile/Features/Camera/CameraView.swift) AVFoundation decodes each frame and supplies its orientation and presentation timestamp. Vision passes a square, letterboxed frame to the bundled Core ML model, configured for CPU and Neural Engine. Class metadata maps the model outputs to player, ball and paddle boxes in source-image coordinates. [Importer](../ios/VantageMobile/Library/RunImporter.swift) · [Analyzer](../ios/VantageKit/Sources/VantageKit/VideoAnalyzer.swift) · [Detector](../ios/VantageKit/Sources/VantageKit/Detector.swift)
2. The analyzer writes one raw detection record per frame to `detections.jsonl`. The ball tracker uses recent motion to choose among candidates and rejects stationary clutter. The app saves a timestamped playback track alongside the raw detections and rebuilds it when the cache is missing or incompatible. It can interpolate short gaps within one track for display. Only frames with an observed, selected ball count toward tracked coverage. [Detection timeline](../ios/VantageKit/Sources/VantageKit/DetectionTimeline.swift) · [Tracker parity fixtures and tests](../ios/VantageKit/Tests/VantageKitTests/BallTrackerParityTests.swift)
3. The app writes `run.json` on completion. A saved run in `Documents/Runs/<id>/` holds the copied video, detections, metadata and a thumbnail when available. Cancellation discards unfinished work. An imported game shows tracking coverage and playback. Once the player marks the court, the phone computes rallies, net crossings, projected speed, bounce candidates and court positions from the saved detections. These estimates can be reopened offline. [Run store](../ios/VantageMobile/Library/RunStore.swift) · [Game detail](../ios/VantageMobile/Features/GameDetail/GameDetailView.swift)

The phone and desktop web app use the same trained weights in different runtimes. The Core ML exporter records the checkpoint hash, class names and operating threshold. Tests replay fixed Python tracker decisions in Swift, while separate comparisons check differences introduced by model conversion. [Model card](../ml/models/pickleball-v1.json) · [Core ML export and comparison](../tools/coreml/README.md)

## Desktop analysis and review

The browser sends its upload to `vantage-app`, the local Python HTTP server. A worker prepares constant-frame-rate video and returns a preview for calibration. The player marks the near-left, near-right, far-right and far-left corners. A homography maps image points onto the court in metres. The server runs the detector in PyTorch, associates players with ByteTrack and tracks the ball from frame to frame. The browser polls the job for progress. Reloading the page can reattach to a running job. Restarting the server ends unfinished jobs. [Upload worker](../pipeline/vantage/coaching_jobs.py) · [Python pipeline](../pipeline/vantage/main.py)

Each completed game has a run directory containing `tracks.jsonl`, `events.jsonl`, `stats.json`, the analyzed recording (`source.mp4`) and a landing heatmap. The app plays the recording with its sound and draws the detection overlay over it live from `tracks.jsonl`; command-line runs can also write an annotated video with the overlay burnt in. The worker validates the artifacts before publishing the directory. Keeping tracks separate from derived statistics lets the desktop pipeline recompute analysis from compatible cached observations. A net crossing is a proxy for a shot. Projected ball speed uses the court plane, and a bounce near a boundary carries an uncertainty flag. The 3D replay estimates flight from a single view. [Measurement definitions](../pipeline/README.md) · [Replay and coaching](../pipeline/COACHING.md)

## Recording, coaching and storage

Routine tracking and the session guide run locally: on the computer for the desktop app, and on the iPhone, which sends nothing off the device. A requested AI video review sends selected court stills and measurements to the configured provider. Follow-up questions can send additional stills, player descriptions and chat context. The public landing site links to early access and runs separately from the analysis server. [Coaching data sent](../pipeline/COACHING.md#what-is-sent) · [Public site](https://github.com/nebula-vantage/website)

### Open decisions from the Mid 2 review

- **Recording permission.** Local import, sending identifiable stills for coaching, and giving footage to the team for testing or training are separate uses. Before collecting team-held footage, obtain legal review of the consent terms and document permitted uses, retention and withdrawal. The team reported a draft awaiting review at Mid 2. [Requirements](requirements.md)
- **Background compression.** The TA recorded a 12-minute compression time for a 10-minute clip and asked whether players could use their phones during that time. The current iPhone importer runs in the foreground. For a background implementation, keep the source until the compressed copy is verified, persist job progress across interruption, and publish a game only after analysis finishes. Benchmark compression and inference separately, including when the user switches apps. [QA plan](qa-plan.md)

**Course evidence.** Team Nebula, *Mid 2 Presentation*, slides 2–5, 7 and 10, records the Mid 1 follow-ups, survey, on-device implementation and remaining work. The *Mid 2 Presentation Feedback Sheet*, pp. 1–2, records the compression observation and questions about recording consent and team retention.
