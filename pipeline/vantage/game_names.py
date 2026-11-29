"""Readable names for uploaded games (docs/app-experience.md, "Game names").

Phones and cameras name videos by counter or timestamp (IMG_4021.MOV, PXL_20261128_181502.mp4),
which says nothing about the game, so those become "<Weekday> <time of day> game": from the time
in the file name when it has one, else from when the game was analyzed. Any other file name is
kept as the person wrote it, with underscores (and dashes, when there are no spaces) read as
spaces. The iPhone app names games the same way (VantageKit's GameName).
"""

from __future__ import annotations

import re
from datetime import datetime

MAX_LENGTH = 120

# Counter, timestamp and export names that cameras, phones and screen recorders give videos.
_DEVICE_NAME = re.compile(
    r"""^(?:
        (?:img|vid|mvi|mov|dsc[fn]?|dji|gopr|g[hlx]|pxl|mah|video|clip)[ _-]?e?\d   # IMG_4021, GX010123
      | trim\.                                                  # iOS trimmed export: trim.4B2A…
      | rpreplay                                                # iOS screen recording
      | screen[ _-]?recording                                   # macOS/iOS screen recording
      | [\d\s._-]+$                                             # 20261128_181502, 1700000000
      | [0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-                    # UUID (AirDrop, Photos exports)
    )""",
    re.IGNORECASE | re.VERBOSE,
)
# YYYYMMDD then HHMMSS, as in PXL_20261128_181502123, VID_20261128_181502 or 20261128_181502.
_TIMESTAMP = re.compile(r"(20\d\d)(\d\d)(\d\d)[ _T-]?(\d\d)(\d\d)(\d\d)")


def part_of_day(hour: int) -> str:
    if 5 <= hour < 12:
        return "morning"
    if 12 <= hour < 17:
        return "afternoon"
    if 17 <= hour < 21:
        return "evening"
    return "night"


def time_name(when: datetime) -> str:
    """'Saturday evening game'."""
    return f"{when.strftime('%A')} {part_of_day(when.hour)} game"


def _recorded_at(stem: str) -> datetime | None:
    match = _TIMESTAMP.search(stem)
    if not match:
        return None
    try:
        return datetime(*(int(part) for part in match.groups()))
    except ValueError:
        return None


def game_name(filename: str, analyzed_at: datetime) -> str:
    """The name a new game gets from its video's file name (with or without a folder or suffix)."""
    base = filename.replace("\\", "/").rsplit("/", 1)[-1]
    stem = base.rsplit(".", 1)[0] if "." in base.lstrip(".") else base
    return readable_name(stem, analyzed_at)


def readable_name(stem: str, analyzed_at: datetime) -> str:
    """A game's name as shown: a device name becomes the day and time, anything else is kept,
    read as words. Names it already made come back unchanged."""
    stem = stem.strip()
    if not stem or _DEVICE_NAME.match(stem):
        return time_name(_recorded_at(stem) or analyzed_at)
    words = stem.replace("_", " ")
    if " " not in words.strip():
        words = words.replace("-", " ")
    name = re.sub(r"\s+", " ", words).strip()
    if not name:
        return time_name(analyzed_at)
    if name == name.lower():
        name = name[0].upper() + name[1:]
    return name[:MAX_LENGTH].rstrip()
