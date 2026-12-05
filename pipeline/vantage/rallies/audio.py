"""Paddle-hit onsets from a video's audio track.

A pickleball hit is a sharp, broadband pop: a sudden rise in 1-6 kHz energy over a few
milliseconds, which footsteps, voices and wind rarely produce. Onsets are candidates:
neighbouring courts, balls bounced before a serve and hard floors also pop.
"""

import subprocess
from pathlib import Path

import numpy as np


def read_audio(path: str | Path, rate: int) -> np.ndarray | None:
    """Mono float32 samples in [-1, 1] at rate, or None when the video has no audio track."""
    from imageio_ffmpeg import get_ffmpeg_exe

    command = [
        get_ffmpeg_exe(),
        "-nostdin",
        "-hide_banner",
        "-loglevel",
        "error",
        "-i",
        str(path),
        "-map",
        "0:a:0?",  # Optional: a video without audio produces no stream instead of an error.
        "-ac",
        "1",
        "-ar",
        str(rate),
        "-f",
        "s16le",
        "-",
    ]
    result = subprocess.run(command, capture_output=True, check=False)  # noqa: S603 - bundled ffmpeg
    if result.returncode and b"does not contain any stream" in result.stderr:
        return None
    if result.returncode:
        detail = result.stderr.decode(errors="replace")[-500:].strip()
        raise RuntimeError(f"Could not decode audio from {path}: {detail}")
    if not result.stdout:
        return None
    return np.frombuffer(result.stdout, np.int16).astype(np.float32) / 32768


def hit_onsets(samples: np.ndarray, rate: int, config: dict) -> list[float]:
    """Times (s) where band energy jumps by more than rise_db within one hop."""
    cfg = config["audio"]
    hop = max(1, round(rate * cfg["hop_s"]))
    count = len(samples) // hop
    if count < 2:
        return []
    frames = np.asarray(samples[: count * hop], np.float32).reshape(count, hop)
    power = np.abs(np.fft.rfft(frames, axis=1)) ** 2
    freqs = np.fft.rfftfreq(hop, 1 / rate)
    band = (freqs >= cfg["band_low_hz"]) & (freqs <= cfg["band_high_hz"])
    level = 10 * np.log10(power[:, band].sum(axis=1) + 1e-10)
    rise = np.diff(level, prepend=level[0])
    # The peak of each rise, so one pop spread over two hops counts once.
    peaks = np.flatnonzero((rise > cfg["rise_db"]) & (rise >= np.append(rise[1:], -np.inf)))
    onsets: list[float] = []
    for index in peaks:
        time_s = float(index * hop / rate)
        if not onsets or time_s - onsets[-1] >= cfg["min_interval_s"]:
            onsets.append(time_s)
    return onsets


def video_hit_onsets(path: str | Path, config: dict) -> list[float] | None:
    """Hit onsets of a video's audio, or None when it has no audio track."""
    rate = config["audio"]["sample_rate"]
    samples = read_audio(path, rate)
    return None if samples is None else hit_onsets(samples, rate, config)
