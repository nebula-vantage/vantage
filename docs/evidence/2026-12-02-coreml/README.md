# Core ML ball tracking on four external pickleball clips

On December 2, 2026, the candidate located 161 of 320 manually marked visible balls (50.3% recall). Of its 164 reported positions on those frames, 161 were correct (98.2% precision). Both the raw detector and the tracker fell below the team's target of more than 60% recall on this benchmark. The result supports retaining visible tracking gaps during review. The independent field check using permission-cleared matches and the physical-iPhone match-hour test remain open. [Field check #35](https://github.com/nebula-vantage/vantage/issues/35) · [Phone check #36](https://github.com/nebula-vantage/vantage/issues/36)

| View | Visible hand keyframes | Raw correct | Raw wrong | Tracked correct | Tracked wrong | Tracked recall |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Burlington, low corner | 62 | 43 | 0 | 40 | 0 | 64.5% |
| Wolverine, mid corner | 46 | 27 | 14 | 26 | 3 | 56.5% |
| Outdoor webcam, high baseline | 69 | 44 | 0 | 44 | 0 | 63.8% |
| Indoor doubles, mid baseline | 143 | 62 | 0 | 51 | 0 | 35.7% |
| **All four clips** | **320** | **176** | **14** | **161** | **3** | **50.3%** |

Raw detector precision was 176/190 (92.6%) and recall was 176/320 (55.0%). The detector missed 144 visible balls and the tracker missed 159. A position outside the scoring radius counts as both a miss and a wrong prediction. The source provides no verified absent-ball frames, so these precision figures measure wrong locations on visible frames. They do not estimate false alarms during dead time.

**What changed after tracking.** On 156 frames, the raw and tracked positions were both correct. Of the other 20 correct raw positions, the tracker omitted 18 and selected a wrong position on 2. Of 14 wrong raw positions, the tracker corrected 5, omitted 8, and retained a wrong position on 1. Neither produced a prediction on the remaining 130 frames. The indoor baseline clip accounts for 92 of the 159 tracked misses. To investigate, label a separate set of indoor baseline clips and inspect when the detector loses the ball. Keep these four clips frozen and repeat the release check on new held-out matches.

## What was measured

The four clips and their external CVAT annotations came from the source revision pinned by the repository's evaluation adapter. The team had previously benchmarked this dataset with PyTorch. The shipped 0.20 cutoff was chosen on a different clip, topcorner60fps. This run froze all four external clips and all 320 usable human keyframes before inference. It excluded 1,571 interpolations and all ambiguous or unknown frames. Each clip ran from its first to its last frame, totaling 2,951 frames. A correct center falls within 1% of the 1920 × 1080 frame diagonal (22.0 px). Only observed tracked detections count. [Frozen manifest](frozen-manifest.json) · [Upstream data and annotations](https://github.com/arnavchokshi/pickleball/tree/ebad4d37b869042df5fb3465105a50e07c0b841d/eval_clips/ball) · [Source adapter and caveats](../../../ml/EVAL_DATA.md)

The native analyzer ran on an Apple M6 Mac using the iPhone app's Swift detector, preprocessing and tracker, with the default CPU + Neural Engine setting. The exported 1280 px FP16 Core ML model derives from weights SHA-256 `8387f0917367d844c9a46d75d718b379eceffda8b4900fddd03c67f463a6e10c`. The manifest records hashes for the package actually used. Fresh exports may include regenerated package metadata. Throughput on a physical iPhone needs its own timed run. The source states no redistribution license. All clips, labels, and frame-level predictions stay outside this evidence record. [Tested candidate](https://github.com/nebula-vantage/vantage/tree/62856dc35fc6953d0cd44774c21349dfac43fee0) · [Model card](../../../ml/models/pickleball-v1.json)

## Reproduce the counts

Use the candidate revision linked above with the evidence folder available. Run the commands below from the repository root on a Mac with the documented Xcode and Python environment. The first command group downloads the research inputs locally and exports the shipping model. The second runs all four clips and checks input hashes, dimensions, timestamps, frame counts and scoring coverage. The scorer uses the repository's reference tracker. For the reported run, replaying the same detections through Swift's `PlaybackTrackBuilder.add` reproduced the pooled raw and tracked counts.

```sh
uv sync --locked
uv run --locked python ml/fetch_eval_data.py arnav-pickleball
uv run --locked python tools/coreml/export_model.py \
  --weights ml/models/pickleball-v1.pt --ball-confidence 0.20 \
  --output artifacts/pickleball-v1-1280
```

```sh
out=reports/dec02-external-coreml
mkdir -p "$out"
for clip in ml/external/eval/arnav-pickleball/clips/*.mp4; do
  name=$(basename "$clip" .mp4)
  swift run -c release --package-path ios/VantageKit vantage-analyze \
    artifacts/pickleball-v1-1280/VantageDetector.mlpackage "$clip" "$out/$name.jsonl" || exit 1
done
uv run --locked python docs/evidence/2026-12-02-coreml/score.py "$out"
```
