# Contributing to Vantage

Start with the [project setup](README.md#try-the-sample-game). Use the
[issue tracker](https://github.com/nebula-vantage/vantage/issues) or an existing
team Linear issue to track each work item.

## From an issue to a merge

1. Choose a bug, feature or project task. Document the expected result and an
   acceptance check. Identify priority and, for a bug, severity and steps to
   reproduce. Requirements, design and QA work can use the task form.
2. At triage, resolve any “Needs triage” choices and put scheduled work in the
   milestone it serves. Include the issue number or Linear key in a topic
   branch created from the current `main`, such as `fix/42-court-overlay`.
3. Open a PR against `main`, link the issue, and ask a teammate familiar with
   the component to review the change and its verification. Use `Closes #42`
   when merging the PR satisfies GitHub issue 42. If a device run or field
   measurement is outstanding, use `Refs #42` and record the result on the
   issue before closing it. For Linear, link the merged PR or commit in the
   original issue and update its status when its acceptance checks are met.

## Before opening a pull request

- Once per clone, run `uvx pre-commit install`. Each commit then runs the hooks in
  [.pre-commit-config.yaml](.pre-commit-config.yaml): file hygiene, Ruff, actionlint
  and zizmor for workflows, ShellCheck, Hadolint, typos and Gitleaks. Run them on
  every file with `uvx pre-commit run --all-files`. When typos flags a domain term
  or an external name, add it to [_typos.toml](_typos.toml) instead of renaming code.
- Run `uv sync --locked`, `npm ci` and `scripts/test.sh` from the repository root.
  The script runs Ruff and mypy, the Python tests with their coverage floor, ESLint
  and the JavaScript tests, and the Xcode signing-config check. On macOS it also
  runs SwiftLint and the Swift suite with warnings as errors, using the Xcode
  version in [.xcode-version](.xcode-version). In the PR, record which checks you
  ran and any device or dataset the reviewer needs to reproduce the result.
- When changing tracking or calibrated statistics, compare the Python and
  Swift results on the same detections. The [iOS guide](ios/README.md) explains
  how to regenerate the shared test fixtures. For a detector change, update
  the [model card](ml/models/pickleball-v1.json) with the data split and threshold.
- For a Python dependency change, use `uv add` or `uv remove` and include
  [pyproject.toml](pyproject.toml) and [uv.lock](uv.lock) in the same PR.
  The Core ML export group pins the versions used to validate the shipped model.
- Use a conventional title such as `fix(ios): preserve court corners on rotation`.
  The squash merge takes its commit message from the title, so the PR title check
  requires `type(scope): summary`. The type is one of feat, fix, perf, refactor,
  docs, test, build, ci, chore, revert or style, and the scope is optional.
  For visible changes, include a screenshot or a
  short recording made with footage you have permission to share.
- When a change affects the SE 490 requirements, design or QA evidence, update
  the corresponding [project documents](docs/requirements.md). Record material
  AI assistance in the PR and in the [AI usage notes](docs/ai-usage.md).

## What CI checks

Pull requests and pushes to `main` run these workflows. Where a check also runs
locally, the item gives the command.

- **CI** ([ci.yml](.github/workflows/ci.yml)). *Tests and iOS build* runs
  `scripts/test.sh`, then builds the unsigned iOS app with warnings as errors and
  runs the app's tests on the iPhone Simulator. *Rollout dashboard container*
  starts `dashboard/` with a volume and checks its health, sign-in, ingest key,
  storage across a restart and that it runs as an unprivileged user. It also
  validates `dashboard/fly.toml` with flyctl and fails on any critical
  vulnerability with a fix in the image (Trivy). With Docker,
  `docker build dashboard` builds the same image. The landing site's checks live
  in its own repository, nebula-vantage/website.
  *CI result* passes only if every one of these jobs succeeded, so a job that
  failed, was cancelled or never got a runner fails it. It is the one CI check to
  require.
- **Lint** ([lint.yml](.github/workflows/lint.yml)) runs every pre-commit hook on
  all files and Gitleaks over the history:
  `uvx pre-commit run --all-files` and
  `uvx pre-commit run gitleaks-history --hook-stage manual`.
- **CodeQL** ([codeql.yml](.github/workflows/codeql.yml)) scans the workflows,
  Python and JavaScript, also weekly. Alerts appear under Security. A PR that
  adds an alert of high severity or above fails the *CodeQL* check, and `main`'s
  merge rules refuse it until the alert is fixed or dismissed with a reason.
- **Dependency review** fails a PR that adds a dependency with a known high or
  critical vulnerability, or a license outside the list in
  [dependency-review.yml](.github/workflows/dependency-review.yml). Ultralytics is
  the only AGPL-3.0 dependency it allows. It runs on PRs only.
- **PR title** checks the Conventional Commits title described above, on PRs only.
- **Scorecard** ([scorecard.yml](.github/workflows/scorecard.yml)) rates the
  repository's supply-chain practices on `main` and weekly. It does not run on PRs.
- **Fuzz** ([fuzz.yml](.github/workflows/fuzz.yml)) runs the coverage-guided fuzz
  targets in [fuzz/](fuzz/README.md) with ClusterFuzzLite: five minutes on PRs that
  change `pipeline/vantage/` or the fuzzing setup, 30 minutes weekly. A crash fails
  the run and keeps the input that caused it.

## Local data and credentials

Use `input/` for recordings and `output/` for generated games. A game library
may also contain a local account, session data and copies of the footage.
Keep those files off GitHub, including in issues and PR attachments. Use a
synthetic fixture when the original clip or account data is private. The
[training inventory](ml/DATA_SOURCES.md) and [evaluation inventory](ml/EVAL_DATA.md)
record the sources and terms for external data.

Keep provider credentials in your environment, and iPhone signing settings in
`ios/Config/Local.xcconfig`. The tracked
[signing example](ios/Config/Local.xcconfig.example) shows the expected fields.
