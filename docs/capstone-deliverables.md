# Capstone engineering evidence

| What the reviewer needs | Evidence and remaining work |
| --- | --- |
| Product scope and engineering decisions | The project abstract in the [README](../README.md#vantage) and the engineering documents explain the user problem, the 34-player survey, the desktop and iPhone designs and their limitations. [Requirements](requirements.md) · [Design and architecture](design.md) |
| Issues, milestones and reviewed changes | The outline calls for issue type, priority and appropriate severity for code and document changes. Put each remaining task under its milestone, name its acceptance check and branch from the issue. Link the closing commit or reviewed PR when the check passes. Use the dated work record and original PRs for changes already made. [Issues](https://github.com/nebula-vantage/vantage/issues) · [Milestones](https://github.com/nebula-vantage/vantage/milestones) · [Fall work](fall-work.md) |
| Build, QA and releases | A reviewer can run the sample and tests from the README. The CI workflow checks the desktop and iOS code and landing site. Inspect the run for the candidate SHA and attach that build's field and device results as they become available. [QA plan](qa-plan.md) · [CI runs](https://github.com/nebula-vantage/vantage/actions/workflows/ci.yml) · [Contributor guide](../CONTRIBUTING.md) |
| Use of generative AI | The disclosure records how the team used AI, examples of output it checked, and lessons from those checks. Each contributor presenting a result should be able to explain it. [AI usage](ai-usage.md) |

The Linear board records the initial detector choice ([NEB-8](https://linear.app/nebula-vantage/issue/NEB-8), [September 22 implementation](https://github.com/nebula-vantage/vantage/commit/8758a77560bb13e56a85fce1486b873a5fd36841)) and the later fine-tuned model ([NEB-54](https://linear.app/nebula-vantage/issue/NEB-54), [October 14 implementation](https://github.com/nebula-vantage/vantage/commit/e068b5be6f72f44e98631cd9ac4a25c98f657b2f)). The delivery dates come from Git. Some Linear records were entered retrospectively.

The [December 4 milestone](https://github.com/nebula-vantage/vantage/milestone/1) tracks two release checks. [Field recall #35](https://github.com/nebula-vantage/vantage/issues/35) contributes independent ball measurements to [NEB-32](https://linear.app/nebula-vantage/issue/NEB-32), which also covers bounces and line calls. [Match-hour timing #36](https://github.com/nebula-vantage/vantage/issues/36) contributes the sustained device measurement to [NEB-33](https://linear.app/nebula-vantage/issue/NEB-33), which also calls for 30 and 60 FPS footage and a live-processing decision.

## Winter pilot

The player survey shaped the fall priority: players valued correct results and wanted to revisit video after play. The next question is whether players analyze another match after their first review.

| Proposed checkpoint | Evidence and decision |
| --- | --- |
| January · First use | Recruit from the waitlist and two local court sessions. Observe 15 players trying their first upload and calibration. Log where they stop and test the most frequent failure again after a fix. |
| February · Return use | Aim to pilot with five coaches. Record the count of first uploaders who upload again within 14 days and the size of the eligible cohort. The launch plan targets 60%. Ask coaches which timestamped advice they could use with a player. |
| By demo day · Validation | Present field recall, sustained phone speed, calibration failures and repeat usage with denominators. If recruitment falls short, show results from the smaller pilot and identify what those results can establish. |

The [launch plan](go-to-market.md) describes the recruitment channels. The [rollout dashboard](../dashboard/README.md) measures weekly activity in reporting-enabled builds. A weekly return to the app and a second upload within 14 days are distinct outcomes.
