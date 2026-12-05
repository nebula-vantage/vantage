# Ball detection diagnostic

Run from the repository root:

```sh
uv run python pipeline/diagnostics/check_ball_detection.py
```

Use `--input VIDEO`, `--output-dir DIRECTORY`, or `--max-frames 900` to change the
video, output location, or limit analysis to the first 900 consecutive frames.
The default processes `assets/videoplayback.mp4` into `output/ball-motion-diagnostic/`.

The diagnostic calls the production `Detector` once per frame. It records raw YOLO
ball candidates and the independently tracked ball in `frames.jsonl`. Player ByteTrack
never filters the ball candidates. It does not run inference twice or skip frames.
`summary.json` contains counts, configuration, dimensions, and elapsed time.
JPEG examples show raw candidates in yellow and distinguish rejected candidates,
a selected ball, and no raw prediction. Examples are the first 12 qualifying frames
per category spaced at least two seconds apart, not a representative random sample.

Coverage is not ground-truth recall or accuracy. Candidates may include wall signs
and other-court balls; missing detections may include occluded or off-screen balls.
Production video outputs and detection settings are not changed by this diagnostic.

The earlier combined-ByteTrack results are preserved under `output/ball-diagnostic/`
and documented in [the original findings](ball-detection-findings.md). Those results
were captured before the motion-tracker change; the current diagnostic measures the
new pipeline and will not reproduce the legacy post-ByteTrack stage.

## Two-camera line-calling simulation

```sh
uv run python pipeline/diagnostics/two_camera_feasibility.py --self-check
uv run python pipeline/diagnostics/two_camera_feasibility.py --experiments all
```

A Monte Carlo study, not a video diagnostic: it simulates pickleball bounces near the
lines and compares today's bounce estimate with one- and two-camera contact fits. Results
go to `output/two-camera-feasibility/summary.json`; `--tables` reprints them. See
[two-camera line calling](two-camera-line-calling.md) for the findings.

## Rally evaluation

`eval_rallies.py` scores the pipeline's rallies against hand-labeled rallies. Run the
pipeline once per clip, then change the rally settings in `CONFIG` and rerun the
evaluation. It replays the cached `tracks.jsonl` and saved calibration without inference
or rendering, so each run takes seconds:

```sh
uv run vantage --input input/clip.mov --output-dir output/clip --no-annotated-video
uv run python pipeline/diagnostics/eval_rallies.py output/clip ml/labels/rallies/clip.json
```

Label each clip in `ml/labels/rallies/<clip>.json`. Times are seconds in the run's
`prepared.mp4` (the source itself for an MP4 that needed no preparation). A rally starts
at serve contact and ends when the ball is dead:

```json
{"video": "clip.mov", "rallies": [[4.2, 15.8], [31.0, 38.5]]}
```

The report shows:

- **Rallies found**: labeled rallies that overlap at least one predicted rally.
- **Rallies kept**: labeled rallies at least 90% covered by predicted rallies
  (`--keep-fraction` changes this).
- **Play lost**: labeled play outside every predicted rally.
- **Downtime kept**: predicted rally time outside every labeled rally.
- **Predicted rallies with no labeled rally**, and how many predicted rallies each labeled
  rally was split into.

Tune on some clips and report results on others, so the numbers aren't measured on the
same footage the thresholds were fitted to.

`--onsets` also reports paddle-hit sounds (`vantage/rallies/audio.py`, settings in
`CONFIG["audio"]`): how many fall in each labeled rally, and how densely they fall in labeled
play versus downtime. It reads the audio of the video the run analyzed (`prepared.mp4` for
phone recordings, which keeps the sound).
