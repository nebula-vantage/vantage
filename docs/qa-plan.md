# QA plan

Mid 2 set two December 4 milestones for post-game analysis. The team aims to exceed 60% ball recall on real courts and measure sustained iPhone processing speed over a match-hour. The presentation set no minimum phone FPS. Both milestones need evidence from the release candidate.

## Ball accuracy

1. **Freeze the test set before tuning.** Reserve whole matches from multiple courts, indoor and outdoor, with baseline and corner views. Include far balls, occlusion, dead time and distracting objects. Keep every clip from the same recording in one split. Record clip and label hashes, frame ranges, viewpoint and sampling stride in a versioned manifest. Keep restricted video and its permission records outside Git. Use separate footage for development and threshold selection.
2. **Label independently of model output.** A reviewer marks ball centers on the preselected frames, marks an absent ball explicitly, and skips an ambiguous frame. A second reviewer resolves disagreements before the freeze. Record visible, absent and skipped counts. Ensure the detection log covers the full labeled range, because the evaluator skips labels beyond the end of its input.
3. **Score the shipped path.** Run the bundled Core ML model on those clips and save its raw frame records. Pass matching `--labels` and `--detections` pairs to the [ball evaluator](../ml/evaluate_ball.py) with `--radius-diagonals 0.01 --json`. A match is a predicted center within 1% of the image diagonal. Use `raw best` (highest-confidence ball candidate) for the detector and `tracked` for the observed ball position delivered to the player. Interpolated display positions receive no credit.
4. **Decide from counts.** For each row, pool correct observations across clips and divide by all labeled visible-ball frames. The detector meets the detection target when `raw best` recall is strictly greater than 60% before rounding. Apply the same threshold separately to `tracked` recall before accepting the player-facing result. Report precision (correct observations divided by all predictions on scored frames), misses and false detections per court and overall. A wrong position on a visible frame counts as both a miss and a false detection.

The [v1 model card](../ml/models/pickleball-v1.json) records 61.6% tracked recall and 96.2% precision on topcorner (164 visible balls). The team used that clip to select the 0.20 confidence threshold, so it serves as a regression check. The [external pickleball benchmark](../ml/EVAL_DATA.md) reports 60.0% recall and 92.2% precision for PyTorch at that threshold. The independent Core ML gate remains open.

## Physical iPhone and compression

Install the candidate on a physical iPhone, record model, iOS version, build SHA, model hash and power state, and import a locally available one-hour match of known resolution, frame rate and frame count. Time the foreground analysis from the first analysis progress update until the game is saved. Record Photos import time separately. Verify the saved frame count against the source. Report processed frames divided by wall seconds, minutes per match-hour, and any thermal slowdown or interruption. Per-frame inference latency in the [analyzer](../ios/VantageKit/Sources/VantageKit/VideoAnalyzer.swift) excludes copying, decoding and saving. A Mac timing or an extrapolated short clip leaves the match-hour milestone open.

The TA reported **12 minutes to compress a 10-minute video**. Repeat on the same 10-minute content at 1080p/30, 1080p/60 and 4K/60 when available. For each input, record codec, input/output bytes, elapsed compression time, device and whether the user can switch apps or lock the screen. Check output duration, playback and ball visibility against the original. If the candidate only copies the video, record that result and leave compression time unmeasured. Treat background completion as an open requirement until a playable, complete output survives the switch or lock. The [current iPhone import flow](../ios/VantageMobile/Library/RunImporter.swift) expects analysis to pause in the background.

## Regression and manual checks

On every PR, [CI](../.github/workflows/ci.yml) runs [the test script](../scripts/test.sh) for Python lint and formatting, pipeline/ML/Core ML unit tests, JavaScript transport tests and syntax, the signing configuration check and VantageKit Swift tests. The tracker and statistics fixtures compare Swift ball selections, court projections and match estimates with the Python reference. CI restores or exports the Core ML package and builds the unsigned iOS app. A separate job builds the landing-site container and checks its served files. Physical-device timing and labeled court accuracy require separate runs.

| Manual case | Expected result |
| --- | --- |
| Field recording or team reuse | Record only after the required participant and venue permissions are in place. With local review permission alone, exclude footage from team retention, training, and external coaching. |
| iPhone Photos import and recovery | Complete an offline import of a clip already on the phone. Scrub to known timestamps and check overlay alignment. Mark the four court corners, reopen the game and check a measured rally or landing against the recording. Cancel a second import and relaunch. Only completed runs appear. |
| Local web upload and calibration | Upload a fixed-camera game, mark its four outer corners, analyze and reopen the saved game. Compare replay positions and a rally timestamp to the source. Cancel a separate job and confirm the library remains usable. |
| Sparse or misleading footage | Use a clip with an occluded ball, a bright shirt or an adjacent court. Inspect false tracks and check the review screen explains limited evidence. Verify unavailable metrics display as unavailable. |
| Background compression | Switch apps and lock the phone during the compression experiment above. Record progress, resume behavior, output integrity and interruption recovery for each case. |

For each candidate, attach the CI run, frozen-set version, evaluator counts, phone timings and manual outcomes to the PR or release record. Keep identifying footage private. Record any failed or unrun gate with its owner and retest condition before claiming that milestone.

Team Nebula's Mid 1 presentation, slides 3, 9 and 12, covers frame coverage, hand labels and phone speed. Mid 2 slide 10 defines the recall and iPhone milestones. The Mid 2 feedback sheet, pp. 1–2, requests compression benchmarks, background use and recording permissions.
