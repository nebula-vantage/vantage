# Vantage 1.0 App Store submission

**Status: App Store Connect accepted the upload; processing was the last reported state. Not submitted for App Review or released.** Version **1.0.0 (5)** uses the existing App Store Connect record, **Vantage: Sports Tracking**, and bundle ID `com.vantage.detectorprototype`. Keep the existing TestFlight builds and the iPhone library. The separate local 0.3.0 (4) Camera archive is preserved; it is not the source for this candidate, and its TestFlight status is not verified here.

> This checklist describes the already-uploaded artifact **1.0.0 (5)**, not a build from current main. The merged source preserves main's redesigned camera and court/stats flow, test targets and conditional usage reporting, and integrates the release sharing and account-free flows. Producing a new public candidate requires a fresh build number, hardware checks, review notes and App Privacy answers for that exact binary.

## What changed for public review

- A fresh install opens Games without an account. An optional local profile can still be created from Account. Existing users who explicitly sign out keep their sign-in screen; deleting the local profile returns the app to the account-free library without deleting games.
- Help & privacy is available without an account. It explains on-device storage, explicit sharing, deletion, limits and links to the proposed public policy and support pages. Exports, background analysis and the detector are unchanged.
- Removed beta branding from the main navigation and clip feedback. Sampled camera overlays still have an explicit experimental label and do not claim accurate live match stats.
- `privacy.html` and `support.html` in [nebula-vantage/website](https://github.com/nebula-vantage/website) use the owner-approved support address `vantage@bunch.games`. The Docker build serves both pages. **The existing Fly URLs still return 404; the pages are not deployed.**

## Listing draft (English Canada)

- **Name:** Vantage: Sports Tracking
- **Subtitle:** Pickleball Video Review
- **Primary category:** Sports (owner to confirm)
- **Keywords:** `pickleball,ball tracking,match analysis,replay,practice,video,slow motion,court,rally,paddle`
- **Support URL:** `https://vantage-landing.fly.dev/support.html` (after deployment and verification)
- **Privacy Policy URL:** `https://vantage-landing.fly.dev/privacy.html` (after deployment and verification)
- **Marketing URL, optional:** `https://vantage-landing.fly.dev/`
- **Copyright:** Owner to enter the correct year and legal rights holder.

### Description

Review your pickleball games on iPhone. Record a clip in Vantage or import one from Photos or Files, then replay it with ball tracking overlays. Scrub to a moment or slow it down for a closer look.

Mark the court to see estimated rallies and net crossings. Share a replay with its overlays drawn into the video, or send a recap as a card, vertical image, or transparent sticker.

Vantage analyses your clips on-device. No account is required, and the app does not upload your videos for processing. For the clearest tracking, use a steady camera with the whole court visible. Live overlays are sampled, and match estimates are not official scores or paddle-hit counts.

### Promotional text (optional)

Record or import a pickleball clip, review the ball trail in slow motion, and share an annotated replay or stats card.

### App Review notes

> No sign-in or demo credentials are required. A fresh install opens Games. In **Analyze a video**, select a short playable pickleball clip from Photos or Files. Alternatively, tap **Record & get live feedback**, allow camera access and record a short clip on a physical iPhone. Microphone access is optional. Tap **Finish & analyze** to save the recording and run offline analysis. A short recording without a court can demonstrate recording and replay, but it will not produce useful pickleball tracking or court stats.
>
> Open the completed game and tap **Review video & overlays** for scrubbing and playback speed. For a clip that shows the full court, tap **Mark court & calculate stats** and mark the four outer corners. Stats are estimates, not a scorekeeper or line judge. **Share game** exports a video or a locally rendered stats image. Add-only Photos permission is requested only if you tap **Save image**.
>
> If you choose to create an optional local profile, it does not sync and can be deleted in **Account → Delete local account**. The video library is managed separately. No review account or remote service is needed.

**Sign-in required:** No, for **1.0.0 (5)** only. Prior beta builds had a different first-launch flow. Use a monitored review contact name, email and phone supplied by the owner; do not reuse Apple ID credentials. If providing a review clip or a recording in the release screenshots, use footage with explicit permission for that purpose.

## Blockers and release order

1. **Detector distribution rights: owner confirmed.** The owner confirmed permission to publicly distribute the bundled Ultralytics-based model on 2026-12-03 UTC. The model card is `ml/models/pickleball-v1.json`. Keep any supporting agreement outside the repo and check applicable notices and dataset attributions against `ml/DATA_SOURCES.md`. The confirmation concerns the model; only the owner should attest to the complete app's content rights in App Store Connect.
2. **Public support and privacy.** Email approved: `vantage@bunch.games`. Deploy from the [website repository](https://github.com/nebula-vantage/website) root with `fly deploy --remote-only --ha=false` using an account that can deploy `vantage-landing`. Fly CLI `auth whoami` reported no token when checked. Sign in through Fly's browser flow on the Mac, not by sharing credentials. After deploy, confirm both HTTPS URLs return the expected pages. The in-app links point there; do not submit with dead links.
3. **Hardware and screenshots.** Test this candidate on a physical iPhone: fresh launch without credentials, Photos/Files, recording with and without microphone, lock/background analysis recovery, orientation, annotated MP4 sharing, save/copy PNG, and upgrade from TestFlight without losing saved games. The phone was unavailable during the simulator follow-up. There is a correctly sized first-launch screenshot in `reports/app-store-v1/iphone-6.9-games.png` (opaque RGB, 1320 × 2868). Capture additional library, replay and sharing screens with footage cleared for public use. Do not use synthetic QA stats as if they were actual results. The exported app targets iPhone only (`UIDeviceFamily = [1]`). See Apple's [screenshot sizes](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/).
4. **App Store Connect record.** Create **1.0.0** under **Distribution** on the existing app. Add the listing, screenshots, review notes and owner contact details. Owner must confirm the age-rating questionnaire, content rights, export-compliance answers, privacy disclosures, availability and pricing. Build 5 was built before this branch was integrated with main's configurable usage reporter. Check data collection for the exact submitted binary and any linked support/SDK flows. Do not copy the build 5 privacy answers to a build with reporting configured. No pricing or regions are selected by this work.
5. **Attach and submit.** Build 5 has already been uploaded; do not re-upload it. After processing, clearance of the remaining blockers and completion of metadata, select build 5 under **Distribution → 1.0.0**. Set **Manually release this version**, add the version for review, and submit. After Apple approves it, release when the owner confirms the date. Do not auto-release or create a second bundle identifier.

## Build and verification

- Signed archive: `~/Library/Developer/Xcode/Archives/Vantage-beta-20261202T030709Z.xcarchive`.
- App Store distribution export: `~/Library/Developer/Xcode/Archives/Vantage-1.0.0-5-AppStore-export-20261202T030905Z/VantageMobile.ipa`. Export is local only; App Store validation/approval and public availability are not implied.
- Full `bash scripts/test.sh` passed: **251 pipeline, 98 ML, 15 Core ML tooling and 63 Swift tests**, plus lint/format, browser checks and signing policy. The candidate compiles for Simulator and device. The exported IPA has the expected 1.0.0 (5) identity, non-device-bound App Store provisioning profile, camera/mic/Photos purpose strings and privacy manifest. No video or audio files ship in the IPA. Both website pages served HTTP 200 in local testing.
- Dedicated iPhone 17 Pro Max Simulator: a clean **Release** install opened Games without a profile. In **Debug**, with no profile, two synthetic imports each ran 30 unique frames and preserved identical source bytes; the share view produced a 1080 × 570 PNG and an H.264 MP4 with AAC audio. Reinstalling Release retained the completed game. These checks passed in separate invocations after intermittent simulator timeouts. See `reports/app-store-v1/simulator-results.json`. They are not a native photo-picker, physical camera, real-world tracking, or recipient playback test.
- Upload accepted **2026-12-03T01:02:30Z** via Xcode's App Store Connect export. Last response: “Uploaded package is processing.” Evidence: `reports/app-store-v1/app-store-upload.json` and `/tmp/vantage-public-appstore-upload-20261203T010119Z.log`. Processing completion and build attachment are not yet verified.
- Other logs: `/tmp/vantage-appstore-tests.log`, `/tmp/vantage-appstore-archive.log`, `/tmp/vantage-appstore-export.log`.

References: [Apple App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) (including 5.1.1 privacy and account access), [Apple submit an app for review](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-app/), [Ultralytics licensing](https://www.ultralytics.com/license). The licensing check is a release prerequisite, not legal advice.
