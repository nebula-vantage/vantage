# Vantage

[![CI](https://github.com/nebula-vantage/vantage/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/nebula-vantage/vantage/actions/workflows/ci.yml?query=branch%3Amain)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Python 3.13](https://img.shields.io/badge/python-3.13-3776AB?logo=python&logoColor=white)](.python-version)
[![iOS 18+](https://img.shields.io/badge/iOS-18%2B-000000?logo=apple&logoColor=white)](ios/README.md)

Vantage helps pickleball players review a match recorded with one fixed phone camera.
Import the recording after play, mark the court corners and use the tracking overlay to
check a rally or a possible bounce against the video. Both apps coach a game from its
measurements, with review moments and a practice plan; on the iPhone the coach runs on the
device. The desktop app adds an estimated 3D replay and an optional AI video coach. Each
iPhone or desktop keeps its own account and games.

**Team Nebula · Group 18 · University of Waterloo SE 490**

| Course name | GitHub username |
| --- | --- |
| Muneeb Farrukh | [Muneeb-F](https://github.com/Muneeb-F) |
| Faseeh Irfan | [faseehirfan](https://github.com/faseehirfan) |
| Derek Li | [rejieli](https://github.com/rejieli) |
| Peter Wang | [petemango](https://github.com/petemango) |
| Jacob Zhou | [zhoujacob](https://github.com/zhoujacob) |

[Requirements](docs/requirements.md) · [Design and architecture](docs/design.md) ·
[QA plan](docs/qa-plan.md) · [Fall work and milestones](docs/fall-work.md) ·
[Capstone engineering evidence](docs/capstone-deliverables.md) · [AI usage](docs/ai-usage.md) · [Contributing](CONTRIBUTING.md)

## Try the sample game

Install [uv](https://docs.astral.sh/uv/getting-started/installation/) (on macOS, `brew install uv`).
In a terminal, clone the repository and start the app:

```sh
git clone https://github.com/nebula-vantage/vantage.git
cd vantage
uv sync --locked
uv run --locked vantage-app --open
```

The app opens at <http://127.0.0.1:8765/games>. Create a local account, then select
**Sample game** in Games. Open the 3D replay to inspect the synthetic rally. This path
works without a recording, a phone or an AI provider account. The sample illustrates
the interface. For an example of tracking on real footage, watch the 20-second desktop
pipeline demo below.

https://github.com/user-attachments/assets/172193ca-42d6-488d-ad7e-fb9f65463d10

## Analyze a recording

- **Desktop browser.** Choose **Upload video**, select a fixed-camera clip showing the
  whole court, and mark near-left, near-right, far-right and far-left. Choose **Run
  analysis**, then open the saved game for annotated playback, court statistics, replay
  and coaching. The server runs on your computer and uses the weights in `ml/models/`.
  Requesting an AI video review sends selected stills and measurements to the configured
  provider. [Coaching setup and privacy](pipeline/COACHING.md)
- **Command line.** Put a recording in `input/` and run
  `uv run --locked vantage --input input/game.mp4 --output-dir output/game`. The CLI
  downloads generic YOLO weights on first use. Its output includes an annotated video
  and `stats.json`. Team members can also download `sideview.MOV` into `assets/` from
  the [team Drive](https://drive.google.com/drive/folders/1SdQtkB20qAhdSWJeDpUTPMgY6hVcE1Hu).
  [CLI setup, offline use and outputs](pipeline/README.md)
- **iPhone.** The app on `main` records with the rear camera or imports from Photos, then runs the detector and ball tracker
  on-device. Keep the app in the foreground during analysis. Open the saved game to
  check its overlays and mark the court for estimated statistics, then open **Coaching**
  for review moments, a practice plan and questions about the game, all on the iPhone,
  with nothing uploaded. The separately built
  TestFlight beta has its own release cycle. [iPhone guide](ios/README.md)

## Architecture

| Component | Role |
| --- | --- |
| [Desktop pipeline](pipeline/README.md) | Python runs the detector, tracks players and the ball, and projects detections onto a calibrated court to estimate shots, rallies and landing spots. |
| [Desktop web app](pipeline/COACHING.md) | `vantage-app` serves the browser interface and the local Games library. Uploads run through a separate analysis process. Playback, replay and coaching use the saved results. |
| [Model training and evaluation](ml/README.md) | Labels, training scripts and evaluations for the pickleball detector. The repository includes its trained weights and [model card](ml/models/pickleball-v1.json). |
| [Core ML tools](tools/coreml/README.md) | Convert the trained weights into an iOS model under `artifacts/` and generate parity fixtures from the Python tracker and statistics engine. |
| [iPhone app](ios/README.md) | The `VantageMobile` SwiftUI app uses the `VantageKit` Swift package for on-device analysis. Tests compare Swift output with the Python fixtures. |
| [Public site](https://github.com/nebula-vantage/website) | Standalone static landing page and signup link, in its own repository and hosted separately from the local analysis app. |
| [Rollout dashboard](dashboard/README.md) | Takes the iPhone app's anonymous usage events and shows the TestFlight rollout by week: installs, active people, retention and feature use. Runs on Fly as `vantage-rollout`. |

The web and iPhone apps share a [screen and interaction guide](docs/app-experience.md).
Single-camera positions, heights and bounce calls are estimates. At the threshold chosen
on one held-out clip, the iPhone tracker recovered 61.6% of visible labeled balls at
96.2% precision. The generic model recovered 39.6% on that clip. [Evaluation and limitations](ml/README.md#current-baseline-topcorner60fps-evaluation-set-164-visible-balls)

## Build and test

Python 3.13 is pinned in [.python-version](.python-version). `uv sync --locked` installs
the shared environment, including Ruff and mypy, from [uv.lock](uv.lock). Install Node.js
24 and run `npm ci` for the JavaScript checks. On macOS, install the full Xcode version
pinned in [.xcode-version](.xcode-version) for the Swift package and iOS build.

```sh
uvx pre-commit install   # once per clone: checks each commit
scripts/test.sh
```

The script runs Ruff and mypy, the Python tests for the pipeline, ML and Core ML tools with
a coverage floor, ESLint and the JavaScript tests, and a check on iOS signing settings. On
macOS it also runs SwiftLint and the VantageKit Swift tests with warnings as errors. The
pre-commit hooks check formatting, workflows, shell scripts, Dockerfiles, spelling and
secrets. `uvx pre-commit run --all-files` runs them on every file.

[GitHub Actions](.github/workflows) runs on pull requests and pushes to `main`. **CI** runs
the script, builds the unsigned iOS app with warnings as errors and tests it on the iPhone
Simulator. It also checks the rollout dashboard's container over HTTP, validates its Fly
configuration and scans its image for fixable critical vulnerabilities. Its **CI result**
job passes only if every one of these jobs succeeded, so it is the one CI check to require. **Lint** runs the pre-commit hooks and scans the Git history for secrets.
**CodeQL** scans the workflows, Python and JavaScript. **Dependency review** fails a pull
request that adds a dependency with a high-severity vulnerability or a license outside its
list. **PR title** checks for a Conventional Commits title, which the squash merge uses as
the commit message. **Scorecard** rates the repository's supply-chain practices on `main`. **Fuzz** runs the
[fuzz targets](fuzz/README.md) on PRs that change the desktop app's Python code, and weekly.
See [Contributing](CONTRIBUTING.md) for the pull request workflow and how to run each check.

## Deploy

- **iPhone development build.** On a Mac with Xcode, export the committed weights using
  the [Core ML export command](tools/coreml/README.md). Copy
  `ios/Config/Local.xcconfig.example` to `ios/Config/Local.xcconfig` and enter your
  Apple team ID and bundle ID suffix. Connect and unlock a development-enabled iPhone,
  then run `ios/scripts/run_on_iphone.sh` to build, sign, install and launch the app.
  [Device and Simulator instructions](ios/README.md#run-on-your-iphone-free-apple-id-no-paid-developer-program)
- **Public landing page.** The site lives in [nebula-vantage/website](https://github.com/nebula-vantage/website), whose
  CI checks it and deploys `main` to the Fly.io app `vantage-landing`; its
  [README](https://github.com/nebula-vantage/website#publish) covers previews and manual deploys.
- **Rollout dashboard.** Maintainers signed in to the Fly.io account that owns
  `vantage-rollout` can publish `dashboard/` from the repository root with
  `fly deploy ./dashboard --remote-only --ha=false`. Its secrets and removing a test
  phone are in the [dashboard guide](dashboard/README.md#deploy).
- **Desktop analysis.** Run `vantage-app` on the computer holding the recordings.
  The default library is `output/`. Use `--runs-dir` to open a different library.

## Community

[Contributing](CONTRIBUTING.md) · [Code of conduct](CODE_OF_CONDUCT.md) ·
[Security policy](SECURITY.md) · [Getting help](SUPPORT.md)

## License

Vantage's source code is available under the [MIT License](LICENSE). The detector
weights, training data and fonts keep their own terms, which the
[third-party notices](NOTICE.md) list.
