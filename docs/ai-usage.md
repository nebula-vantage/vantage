# How Vantage uses AI

## During development

The repository records Claude Code assistance with the web and iPhone interface, including court-corner marking, review of landing spots and the link between the selected player and replay. Claude Code also helped draft the launch positioning. The implementation changes and the marketing draft can be inspected separately. [Interface PR](https://github.com/nebula-vantage/vantage/pull/22) · [Go-to-market PR](https://github.com/nebula-vantage/vantage/pull/23)

For this capstone documentation PR, OpenAI Codex drafted the requirements, architecture, QA plan and this disclosure. It checked the drafts against the Mid 1 and Mid 2 presentations, TA feedback, current source, test workflow and model card. The benchmark figures come from the project records. No court trial, legal review or physical iPhone benchmark was performed for this documentation change.

OpenAI Codex implemented the first-run iPhone introduction and its migration and UI tests. The walkthrough describes features available in the native app and uses a synthetic sample game for the review path.

Claude Code (Opus 5.5) ported the desktop's local coach to the iPhone as VantageKit's `Coach`, built the Coaching screen, and wrote the parity fixtures, unit tests and UI test. The fixtures record the Python coach's reports and answers for the sample game, two measured games and eight variants, and the Swift coach must match them word for word. The iPhone coach uses no generative model: its answers are the session guide's fixed responses, filled in from the game's measurements on the device. It was checked in the iPhone Simulator on the synthetic sample game, not on a physical iPhone or a recorded match.

## In the product

| Use | Inputs and outputs | What to check |
| --- | --- | --- |
| Detect players, balls and paddles | The team fine-tuned YOLO26n on pickleball images, using a COCO teacher for player and many paddle labels. PyTorch on desktop and the exported Core ML model on iPhone produce boxes and scores. The tracker uses those observations to follow the ball over time. | Compare against hand labels on held-out footage. Inspect missed far-court balls and false detections on bright clothing. Training sources, licenses and the confidence threshold are recorded in the [data inventory](../ml/DATA_SOURCES.md) and [model card](../ml/models/pickleball-v1.json). |
| Review a saved game | When a player requests a video review on desktop, Claude Code, Codex or the Anthropic API sends selected stills and measurements to the corresponding provider. Follow-up requests can include the question, earlier conversation, a player description and more stills. The provider returns advice tied to game moments. | The app checks evidence references and timestamps. A player can replay the cited moment to judge the advice. Sampled stills can miss a contact or the sequence of a swing. [Video coach and privacy](../pipeline/COACHING.md#ai-video-coach) |
| Answer a text question | A separately configured text option sends the compact report, question and recent chat when selected, either to the OpenAI API or, with `VANTAGE_CHAT_PROVIDER=codex`, to ChatGPT through the computer's Codex sign-in under the user's ChatGPT plan. The ordinary local session guide uses the saved analysis and works without a provider. The iPhone's Coaching runs the same session guide on the device; only a Debug simulator demo can ask the Mac's ChatGPT-plan coach. | The text option sends no video frames. Answers name their provider. If a provider response fails validation, the interface identifies the local fallback. [Text chat](../pipeline/COACHING.md#optional-ai-text-chat) |

## Lessons for the next team

- Check generated feature descriptions against an imported game on each platform. The synthetic sample can show a complete game summary while a new iPhone analysis produces a smaller set of measurements.
- Preserve the label and test conditions with every claimed result. A summary that drops “tracker,” the clip name or the threshold-selection method turns a one-clip result into a misleading accuracy claim.
- Keep local inference and external coaching explicit in UI copy. A player can analyze footage offline on iPhone. Asking the desktop video coach to review a game sends images to its provider.

The [SE 490 outline](https://outline.uwaterloo.ca/viewer/view/nv8bsm) asks teams to document where and how they used generative AI, share lessons and be able to explain the submitted work. This disclosure covers uses evidenced in this repository and the preparation of these documents. Contributors can add other tool-assisted work with a link to the relevant change.

For repository evaluation preparation, OpenAI Codex updated the setup and
contributor guides, GitHub templates, and CI configuration. The pull request
records the checks run against these changes.

OpenAI Codex compiled the [fall work timeline](fall-work.md) from Git, pull
requests and the Mid 2 materials. It drafted the December QA schedule, capstone evidence index, issue forms and final presentation. The slide notes identify survey, model and rollout sources and distinguish measurements from proposed pilots.

OpenAI Codex investigated the iOS camera dismissal freeze and wrote the preview
teardown change and regression tests. Simulator checks exercised the camera
and Account screens. A delayed preview disconnect and a synthetic take provided
timing evidence for the fix. Physical camera recording remains a device check.

Claude Code (Opus 5.5) added the repository's quality gates: the MIT license and
community files; Ruff, mypy and a coverage floor for Python; ESLint for JavaScript;
SwiftLint and warnings as errors for Swift; and CodeQL, dependency review, OpenSSF
Scorecard, pre-commit hooks with secret scanning, and CI checks of the site and dashboard
containers. Each pull request records the checks it ran and what it left unverified.

Claude Code (Opus 5.5) redesigned the iPhone app's main screens for clarity: one capture card
for recording or importing a game, Help and Account in the Games header, a sample-game button
in the empty library, a game summary ahead of the detail cards with clip stats folded away, and
Share as its own button on a game. It ran SwiftLint and type-checked the app on a Mac without
Xcode, then relied on CI for the build, the simulator tests and the light and dark screenshots
in the pull request. The privacy behaviour and the analysis are unchanged.

Claude Code (Opus 5.5) built the iPhone 3D replay. It ported the desktop's replay
reconstruction and the sample game's generated play to VantageKit, with parity tests
against the Python output for the sample game and three clips analyzed on a phone, drew
the replay in SceneKit, and made every generated sample shot clear the net (one passed
through it). Simulator checks covered light and dark mode, the sample game and an
analyzed game. The replay hasn't been checked on a physical iPhone.
