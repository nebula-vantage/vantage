"""Browser-playback copies of completed annotated videos.

The desktop pipeline's OpenCV MPEG-4 Part 2 output is not supported by major web
browsers. A cached H.264 copy preserves its timeline and overlays while leaving
the analyzed run untouched. Copies are named for their source's path, size and
modification time, so they stay valid across server restarts; prune() removes
those whose video is gone or has changed.
"""

import hashlib
import json
import shutil
import subprocess
import tempfile
import threading
import time
from collections.abc import Iterable
from pathlib import Path

from vantage.tracking_cache import source_signature

CONVERSION_TIMEOUT_S = 300
# A staging folder this old belongs to a conversion that can no longer finish.
STALE_STAGING_S = 3600


def _digest(signature: object) -> str:
    return hashlib.sha256(json.dumps(signature, sort_keys=True).encode()).hexdigest()


class PlaybackCache:
    def __init__(self, cache_dir: Path):
        self.cache_dir = Path(cache_dir).resolve()
        self._lock = threading.Lock()

    def _ready_copy(self, source: Path) -> Path | None:
        try:
            source = Path(source).resolve(strict=True)
            if not source.is_file():
                return None
            signature = source_signature(source)
        except OSError:
            return None
        digest = hashlib.sha256(json.dumps(signature, sort_keys=True).encode()).hexdigest()
        destination = self.cache_dir / f"h264-v1-{digest}.mp4"
        try:
            return destination if destination.stat().st_size > 0 else None
        except OSError:
            return None

    def get(self, source: Path) -> Path:
        """Return a complete H.264 rendition, converting once per source revision.

        One conversion at a time prevents parallel video range/metadata requests
        from starting duplicate encoders. Failed or timed-out conversions leave
        no published or temporary output. Earlier successful revisions remain
        usable until the server removes its disposable cache.
        """
        from imageio_ffmpeg import get_ffmpeg_exe

        # A finished copy needs no lock (copies are published atomically), so one game's
        # conversion, which can take minutes, doesn't hold up videos that are already prepared.
        ready = self._ready_copy(source)
        if ready is not None:
            return ready
        with self._lock:
            source = Path(source).resolve(strict=True)
            if not source.is_file():
                raise ValueError("The session video is unavailable.")
            signature = source_signature(source)
            destination = self.cache_dir / f"h264-v1-{_digest(signature)}.mp4"
            if destination.is_file() and destination.stat().st_size > 0:
                return destination
            self.cache_dir.mkdir(parents=True, exist_ok=True)
            with tempfile.TemporaryDirectory(prefix=".playback-", dir=self.cache_dir) as temporary:
                staged = Path(temporary) / "playback.mp4"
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
                    "-an",
                    "-map_metadata",
                    "-1",
                    "-vf",
                    "pad=ceil(iw/2)*2:ceil(ih/2)*2",
                    "-c:v",
                    "libx264",
                    "-preset",
                    "veryfast",
                    "-crf",
                    "20",
                    "-pix_fmt",
                    "yuv420p",
                    "-fps_mode",
                    "passthrough",
                    "-movflags",
                    "+faststart",
                    str(staged),
                ]
                try:
                    result = subprocess.run(
                        command,
                        stdout=subprocess.DEVNULL,
                        stderr=subprocess.DEVNULL,
                        timeout=CONVERSION_TIMEOUT_S,
                        check=False,
                    )
                except subprocess.TimeoutExpired as exc:
                    raise RuntimeError(
                        "Preparing browser playback took too long. Try a shorter video."
                    ) from exc
                except OSError as exc:
                    raise RuntimeError(
                        "Could not start the browser video converter. Check the Python installation."
                    ) from exc
                if result.returncode or not staged.is_file() or staged.stat().st_size == 0:
                    raise RuntimeError(
                        "Could not prepare browser playback. Check that the session video is complete."
                    )
                if source_signature(source) != signature:
                    raise RuntimeError(
                        "The session video changed while preparing playback. Reload the session."
                    )
                staged.replace(destination)
            return destination

    def prune(self, sources: Iterable[str | Path]) -> int:
        """Remove copies of videos that are gone or have changed (a deleted or re-analyzed
        game) and staging folders a stopped server left behind; keep the copies of
        ``sources``. Returns how many copies were removed."""
        keep: set[str] = set()
        for source in sources:
            try:
                keep.add(
                    f"h264-v1-{_digest(source_signature(Path(source).resolve(strict=True)))}.mp4"
                )
            except OSError:
                continue
        removed = 0
        with self._lock:
            if not self.cache_dir.is_dir():
                return 0
            for entry in self.cache_dir.iterdir():
                if entry.is_symlink():
                    continue
                if entry.name.startswith(".playback-") and entry.is_dir():
                    if time.time() - entry.stat().st_mtime > STALE_STAGING_S:
                        shutil.rmtree(entry, ignore_errors=True)
                elif (
                    entry.name.startswith("h264-v1-")
                    and entry.suffix == ".mp4"
                    and entry.name not in keep
                    and entry.is_file()
                ):
                    entry.unlink(missing_ok=True)
                    removed += 1
        return removed
