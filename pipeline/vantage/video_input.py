"""Convert phone recordings to a constant-frame-rate MP4 before analysis.

iPhone MOV files often have edit lists or variable frame timing, so the container's
frame count overstates the decodable frames and index / fps drifts from playback
time. Re-encoding the visible timeline at a constant rate fixes both.
"""

import json
import subprocess
import tempfile
from pathlib import Path

from vantage.tracking_cache import source_signature

PREPARED_NAME = "prepared.mp4"
# Allow long phone recordings to encode on CPU, but never occupy a worker forever.
PREPARATION_TIMEOUT_S = 30 * 60


def needs_preparation(path: str | Path) -> bool:
    return Path(path).suffix.lower() != ".mp4"


def prepare_video(source: str | Path, output_dir: str | Path) -> Path:
    """Return a CFR H.264 copy of source in output_dir, reusing it while source is unchanged."""
    import cv2
    from imageio_ffmpeg import get_ffmpeg_exe

    from vantage.visualize import verify_video

    source, output_dir = Path(source), Path(output_dir)
    destination = output_dir / PREPARED_NAME
    marker = output_dir / "prepared.json"
    if source.resolve() == destination.resolve():
        raise ValueError("The prepared video must be separate from the source recording.")
    signature = source_signature(source)
    try:
        cached = json.loads(marker.read_text())
        if (
            destination.is_file()
            and destination.stat().st_size > 0
            and cached == {"source": signature, "prepared": source_signature(destination)}
        ):
            return destination
    except (OSError, ValueError):
        pass
    output_dir.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".prepare-", dir=output_dir) as temp:
        staged = Path(temp) / PREPARED_NAME
        # Explicit mapping skips the extra metadata/depth tracks phones add.
        command = [
            get_ffmpeg_exe(),
            "-nostdin",
            "-hide_banner",
            "-loglevel",
            "error",
            "-y",
            "-i",
            str(source),
            "-map",
            "0:v:0",
            "-map",
            "0:a:0?",
            "-map_metadata",
            "-1",
            "-vf",
            "pad=ceil(iw/2)*2:ceil(ih/2)*2",
            "-c:v",
            "libx264",
            "-preset",
            "veryfast",
            "-crf",
            "18",
            "-pix_fmt",
            "yuv420p",
            "-fps_mode",
            "cfr",
            "-c:a",
            "aac",
            "-movflags",
            "+faststart",
            str(staged),
        ]
        try:
            result = subprocess.run(
                command,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.PIPE,
                text=True,
                timeout=PREPARATION_TIMEOUT_S,
                check=False,
            )
        except subprocess.TimeoutExpired as exc:
            raise RuntimeError("Video preparation took too long. Try a shorter recording.") from exc
        except OSError as exc:
            raise RuntimeError(
                "Could not start the video converter. Check the Python installation."
            ) from exc
        if result.returncode:
            raise RuntimeError(
                f"Could not convert {source} to MP4: {result.stderr[-1500:].strip()}"
            )
        capture = cv2.VideoCapture(str(staged))
        try:
            fps = capture.get(cv2.CAP_PROP_FPS)
            frames = round(capture.get(cv2.CAP_PROP_FRAME_COUNT))
            size = (
                round(capture.get(cv2.CAP_PROP_FRAME_WIDTH)),
                round(capture.get(cv2.CAP_PROP_FRAME_HEIGHT)),
            )
        finally:
            capture.release()
        verify_video(staged, frames, size, fps)
        if source_signature(source) != signature:
            raise RuntimeError("The source video changed during preparation. Try again.")
        # Invalidate before publication: a failed metadata write must never associate
        # the new output with a previous source revision.
        marker.unlink(missing_ok=True)
        staged.replace(destination)
        staged_marker = Path(temp) / "prepared.json"
        staged_marker.write_text(
            json.dumps({"source": signature, "prepared": source_signature(destination)}) + "\n"
        )
        staged_marker.replace(marker)
    return destination
