# Vantage: recording and court marking

[Interactive prototype](index.html) · [Three-page PDF](recording-and-court-marking.pdf)

Open `index.html` from the checkout in a modern browser, or run `python3 -m http.server 8000` from the repo root and open `http://localhost:8000/docs/camera-redesign/`. The HTML, CSS, JS and `court.svg` are the editable design files. Footage, detections and recording are simulated. Each mockup is independent, and its edits last until reload.

| Direction | Recording | Court marking | Trade-off |
| --- | --- | --- | --- |
| **01 Camera (recommended)** | Apple Camera–style shutter, fixed viewfinder, optional detection overlay | Dark, video-first workspace with guided pins and a filmstrip | Familiar controls without a dense status panel |
| **02 Match Monitor** | Separate status panel for tracking; right rail in landscape | Timeline highlights saved calibration keyframes | Easier to monitor from a tripod, but the side rail needs more width |
| **03 Clean Take** | Tracking can run without drawing on the image | Light workspace puts the frame picker before the corner steps in portrait | Least clutter while filming; no live visual confirmation of individual detections |

Start with **Camera**. Add the keyframe emphasis from **Match Monitor** when calibration can be saved for distinct parts of a clip. Treat **Clean Take** as an option to keep the viewfinder clear, not a second recording flow users have to learn.

## Try the designs

- **Recording:** In Camera, switch Tracking on and off. Boxes disappear, but the court, controls and finder bounds stay put. Try the grid, then Record and Stop. The landscape mockup starts in the recording state.
- **Marking:** The mockups open with two or three sample pins. Scrub elsewhere to start a new set. Place near left → near right → far right → far left on the outer lines. Drag any pin for a magnified view, or zoom and toggle Pan to move around the frame. Save lights up for a valid four-corner outline. Return to a timestamp to see its own saved or draft pins. Match Monitor landscape includes one saved example at `0:18`.

## iOS handoff

### Recording: keep the preview geometry independent

- The viewfinder gets a stable container per interface orientation and capture aspect ratio. Use the full intended recording frame (aspect fit, black outside the frame). The portraits illustrate what a wide frame looks like in portrait; portrait-native clips should use their own aspect ratio. Don't autotrim, recenter on the ball or change layout when detections turn on, disappear, arrive late or go stale. If a tracking message changes, replace it in a reserved slot.
- Draw grid lines and detections as non-interactive overlays using the same oriented image rectangle as the camera preview. Tracking updates may throttle or drop independently; they must not pause recording or change the crop of the encoded clip. Record remains usable with tracking off or unavailable.
- While idle, allow portrait and both landscape directions. In landscape, put the shutter and tracking toggle in a safe-area-aware thumb rail, with the timer away from the notch. Keep control labels upright. At Record, lock the output orientation/crop for that take. If the phone is rotated mid-take, keep the same recording, timer and encoded framing; only the interface may relayout. No camera-session rebuild on rotation or tracking changes. Handle capture permissions, interruption and finalizing as explicit states; only offer Mark Court once the file is ready.

### Court marking: distinguish screen movement from camera movement

- Pause on a real frame at any timestamp. Scrub with the filmstrip; offer frame stepping in the native editor. Keep the last rendered frame visible while seeking, but disable marking until the shown frame matches the selected timestamp. Use the decoded frame's display orientation consistently for the image, detections and saved calibration.
- The **entire picture** is the hit area, including its edges: no centered target, snap region or crop. Put the timeline, corner instructions and actions outside the image. Pinch to zoom and pan separately from marking (the prototype uses zoom buttons and a Pan toggle); default to fit with a quick Reset. Convert each touch back through the view's fit, pan and zoom into the oriented source-frame coordinates. Store points in that coordinate space, not screen points. Changing orientation or zoom must bring the pins along with the frame. Retain the current app's small off-frame margin as an optional precision aid for corners barely out of view, separate from ordinary letterboxing. If a corner cannot be inferred, prompt the user to pick a clearer frame or skip calibration.
- Store each set with its source timestamp and frame dimensions. Keep drafts when scrubbing and do not carry pins over to a different camera view. Saving at a timestamp replaces only that calibration. On a stationary shot, one calibration can cover the shot. If the camera cuts, pans or zooms, don't silently apply one transform across the clip. For changed static angles, add a set and confirm the time range it applies to. Leave unmarked or continuously moving spans without court-based metrics unless a separate motion-compensation method is validated. The prototype shows timestamped pins, not time-range editing or motion compensation.
- Preserve the existing order and validation (duplicates, crossed or degenerate outlines). In the native editor, use 44 pt minimum control targets, label pins and actions for VoiceOver, offer fine nudge controls, and show validation in text as well as color. If a drag or rotation interrupts placement, retain the last committed point.

### Existing iOS integration

**Camera** is implemented in [`Features/Camera`](../../ios/VantageMobile/Features/Camera) and [`Features/CourtMarking`](../../ios/VantageMobile/Features/CourtMarking). From Games, choose **Record a match**, then review and **Use Video** to open the analysis flow. Photos imports use the same editor. The native editor saves one fixed-view calibration, including its reference frame so it reopens there. Timestamped drafts are separate during editing. Multiple calibrated ranges and motion compensation are not implemented; use a fixed-angle clip for court stats.

## Acceptance checks for implementation

1. Toggle tracking and simulate active, empty and delayed detections. In each orientation, confirm the viewfinder rectangle and recording crop stay the same.
2. Start and stop in portrait, landscape left and landscape right. Rotate during a take. Check uninterrupted audio/video, unchanged recorded orientation and correct overlays after relayout.
3. Scrub from a centered court to a court near each edge. Place pins directly on the video and verify that no chrome blocks the corners. Drag, zoom, pan and rotate; the same source corners should be retained. Revisit the original timestamp to verify its pins are unchanged.
4. For a clip with two camera angles and a moving transition, verify that calibration for each confirmed range covers only that range. The transition should have no court-derived metrics without validated motion compensation.
