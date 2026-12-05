from copy import deepcopy

import numpy as np
from vantage.config import CONFIG
from vantage.records import Detection, FrameRecord, TrajectorySample


def settings():
    return deepcopy(CONFIG)


def record(index, x=100.0, y=100.0, fps=30.0, track_id=1):
    return FrameRecord(
        index, index / fps, ball=Detection((x - 2, y - 2, x + 2, y + 2), 0.9, track_id, 32)
    )


def sample(index, x=3.0, y=5.0, fps=30.0, segment=0, source="observed"):
    return TrajectorySample(index, index / fps, (x * 20, y * 20), (x, y), source, segment, 1)


def sign_in(
    server,
    name="Test Player",
    email="player@example.com",
    password="correct horse",  # noqa: S107 - throwaway account in a temporary test library
):
    """Create the server's account and return the Cookie header a signed-in browser sends."""
    _, token = server.accounts.create(name, email, password)
    return f"vantage_session_{server.server_port}={token}"


AUDIO_RATE = 16000


def noise(seconds, level=0.01, seed=0, rate=AUDIO_RATE):
    """Quiet background hiss, like a court recording between hits."""
    rng = np.random.default_rng(seed)
    return rng.normal(0, level, int(seconds * rate)).astype(np.float32)


def add_pop(signal, time_s, amplitude=0.6, rate=AUDIO_RATE):
    """A few milliseconds of broadband energy with a fast decay - a paddle hit."""
    start = int(time_s * rate)
    length = int(0.01 * rate)
    decay = np.exp(-np.arange(length) / (0.0025 * rate))
    burst = np.random.default_rng(int(time_s * 1000)).normal(0, amplitude, length)
    signal[start : start + length] += (burst * decay).astype(np.float32)
