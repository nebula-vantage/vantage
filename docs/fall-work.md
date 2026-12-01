# Fall 2026 work and December 4 milestones

## Recorded work

Dates use Toronto time. A commit dates a change to the code. Presentation feedback records work discussed outside Git. Neither gives an estimate of hours worked.

| Date | What the team can trace |
| --- | --- |
| Sep 22 | The first desktop pipeline took a match recording, calibrated the court and exported annotated video and statistics. [Initial implementation](https://github.com/nebula-vantage/vantage/commit/8758a77560bb13e56a85fce1486b873a5fd36841) |
| Oct 1 | The side-view recording change also added the separate ball tracker, detection diagnostics and a landing heat map. [Code and tests](https://github.com/nebula-vantage/vantage/commit/5d3a17a29df811ca89f5d3ee7593bc553793ba6c) |
| Oct 13–14 | The team added ball-labeling and evaluation tools, then shipped the fine-tuned pickleball detector. [Evaluator](https://github.com/nebula-vantage/vantage/commit/c8f6951e322c7e67c4c74a4cb082645f1f8f54e8) · [Detector](https://github.com/nebula-vantage/vantage/commit/e068b5be6f72f44e98631cd9ac4a25c98f657b2f) |
| Oct 20–29 | Pipeline packaging was committed on Oct 20 and merged on Oct 24. On Oct 29, the desktop pipeline gained constant-frame-rate conversion for phone recordings. [Packaging commit in PR #1](https://github.com/nebula-vantage/vantage/pull/1/commits/cc5fbf8aae8b9560bceb63c9e259e67be82e427d) · [Video conversion](https://github.com/nebula-vantage/vantage/pull/4) |
| Nov 4–8 | Desktop video coaching and 3D replay landed. The iPhone sign-in and account screens were committed on Nov 7 and merged on Nov 8. [Coaching](https://github.com/nebula-vantage/vantage/pull/13) · [Replay](https://github.com/nebula-vantage/vantage/pull/18) · [iPhone commit in PR #19](https://github.com/nebula-vantage/vantage/pull/19/commits/41d953a6ea4adff1420117909dca08f2595d70c7) |
| Mid 2, November | The team presented survey results from 34 players and set the field-recall and physical-iPhone speed checks. The TA asked for follow-up on recording permissions and compression time. For the original evidence, see Mid 2 slides 4–5 and 10 and the feedback sheet, pp. 1–2. [Requirements and sources](requirements.md) |
| Nov 28–29 | The spectator-filtering fix was committed on Nov 28. It landed the next day in a squash merge containing 115 commits, alongside analysis and phone-interface changes. [Filtering commit in PR #21](https://github.com/nebula-vantage/vantage/pull/21/commits/2d0dc79b8c90875e157e0689fc2356c8c98e4167) |
| Dec 1 | The rollout dashboard, in-app iPhone recording and TestFlight build workflow landed. [Dashboard](https://github.com/nebula-vantage/vantage/pull/29) · [iPhone recording](https://github.com/nebula-vantage/vantage/pull/33) |

## Proposed split for the December 4 checks

The accuracy and phone measurements can run in parallel. Use the same candidate build on both tracks. The [QA plan](qa-plan.md) defines the protocol and acceptance criteria. Record results in the [field-recall issue](https://github.com/nebula-vantage/vantage/issues/35) and [physical-iPhone timing issue](https://github.com/nebula-vantage/vantage/issues/36).

| Day | Ball accuracy | Physical iPhone speed |
| --- | --- | --- |
| Tue, Dec 1 | Verify permission for the selected clips, reserve whole matches, and choose the frames to label. | Identify the phone, install the candidate and stage a cleared one-hour match with a known frame count. |
| Wed, Dec 2 | Label the selected frames without viewing predictions. Have a second reviewer settle ambiguous labels and freeze the manifest. | Run the first full-match analysis in the foreground. Time import separately and record elapsed analysis time, frames saved and interruptions. |
| Thu, Dec 3 | Score the candidate on the frozen labels. Save per-court and pooled counts for the detector and observed tracker. | Check the saved frame count against the source. Investigate timing or thermal anomalies and repeat the run if needed. |
| Fri, Dec 4 | Review precision and recall with the counts. Record whether each recall result exceeds 60%. | Report sustained FPS and minutes per match-hour with the phone, build and run conditions. |

If either track lacks cleared footage or a complete result, record the missing evidence and the next test date. Compression and lock-screen checks have their own protocol in the QA plan.
