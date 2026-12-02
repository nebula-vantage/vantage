# Third-party notices

Vantage's own source code is licensed under the [MIT License](LICENSE). The
repository also contains or depends on third-party work that keeps its own
terms. This file lists the terms that matter to anyone who reuses or
redistributes Vantage.

## Ultralytics YOLO and the detector weights

- The desktop pipeline, the training scripts in `ml/` and the Core ML export in
  `tools/coreml/` depend on [Ultralytics YOLO](https://github.com/ultralytics/ultralytics),
  which is licensed under the [GNU AGPL-3.0](https://github.com/ultralytics/ultralytics/blob/main/LICENSE).
- The detector weights in [`ml/models/`](ml/models) were fine-tuned from
  Ultralytics' YOLO26n weights. Ultralytics distributes its models under
  AGPL-3.0 and sells an [Enterprise License](https://www.ultralytics.com/license)
  for uses that can't meet it. The weights, and the Core ML model that
  `tools/coreml/export_model.py` builds from them for the iPhone app, are not
  covered by this repository's MIT License.

## Training and evaluation data

The detector was trained on the Roboflow Universe datasets listed in
[`ml/DATA_SOURCES.md`](ml/DATA_SOURCES.md), each under CC BY 4.0. That file is
the attribution those licenses require, so keep it with the weights. External
evaluation clips listed in [`ml/EVAL_DATA.md`](ml/EVAL_DATA.md) are downloaded
locally for measurement and are not redistributed here.

## Fonts

Bricolage Grotesque, IBM Plex Sans and IBM Plex Mono are licensed under the
SIL Open Font License 1.1. A copy of each license sits beside the font files in
`site/assets/fonts/`, `pipeline/vantage/web/fonts/` and
`ios/VantageMobile/Resources/Fonts/`.

## Other dependencies

Python dependencies are pinned in [`uv.lock`](uv.lock). The iPhone app and the
VantageKit package use only Apple frameworks. Each package keeps its own
license, as stated in its metadata. Notable ones:

| Package | License |
| --- | --- |
| Ultralytics | AGPL-3.0 |
| OpenCV (`opencv-python`) | Apache-2.0 |
| PyTorch | BSD-style, with bundled components under their own licenses |
| NumPy | BSD-3-Clause |
| coremltools | BSD-3-Clause |
| imageio-ffmpeg | BSD-2-Clause; the FFmpeg binary bundled in its wheels is under the LGPL or GPL |
| lap | BSD-2-Clause |
| Anthropic Python SDK | MIT |
| PyYAML | MIT |
