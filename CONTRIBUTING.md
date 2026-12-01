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

- Run `uv sync --locked` and `scripts/test.sh` from the repository root. The
  script runs Ruff, the Python and browser tests, and the Xcode signing-config
  check. On macOS it also runs the Swift suite using the Xcode version in
  [.xcode-version](.xcode-version). In the PR, record which checks you ran and
  any device or dataset the reviewer needs to reproduce the result.
- When changing tracking or calibrated statistics, compare the Python and
  Swift results on the same detections. The [iOS guide](ios/README.md) explains
  how to regenerate the shared test fixtures. For a detector change, update
  the [model card](ml/models/pickleball-v1.json) with the data split and threshold.
- For a Python dependency change, use `uv add` or `uv remove` and include
  [pyproject.toml](pyproject.toml) and [uv.lock](uv.lock) in the same PR.
  The Core ML export group pins the versions used to validate the shipped model.
- Use a conventional title such as `fix(ios): preserve court corners on rotation`.
  For visible changes, include a screenshot or a
  short recording made with footage you have permission to share.
- When a change affects the SE 490 requirements, design or QA evidence, update
  the corresponding [project documents](docs/requirements.md). Record material
  AI assistance in the PR and in the [AI usage notes](docs/ai-usage.md).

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
