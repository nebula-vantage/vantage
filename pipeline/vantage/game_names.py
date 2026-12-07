"""Readable names for uploaded games (docs/app-experience.md, "Game names").

Phones and cameras name videos by counter or timestamp (IMG_4021.MOV, PXL_20261128_181502.mp4),
which says nothing about the game, so those become "<Weekday> <time of day> game": from the time
in the file name when it has one, else from when the game was analyzed. So do long names that
tools and datasets make, joined by underscores or dashes with a code in them. Any
other file name is kept as the person wrote it, with underscores (and dashes, when there are no
spaces) read as spaces. The iPhone app names games the same way (VantageKit's GameName).
"""

from __future__ import annotations

import re
from datetime import UTC, datetime
from pathlib import Path

MAX_LENGTH = 120

# Counter, timestamp and export names that cameras, phones and screen recorders give videos.
_DEVICE_NAME = re.compile(
    r"""^(?:
        (?:img|vid|mvi|mov|dsc[fn]?|dji|gopr|g[hlx]|pxl|mah|video|clip)[ _-]?e?\d   # IMG_4021, GX010123
      | c\d{4}$                                                 # Sony camera clip: C0042
      | whatsapp[ _-]?video                                     # WhatsApp Video 2026-11-28 at 18.15.02
      | (?:video|movie|clip|untitled)(?:[ _-]?\d+)?$           # a bare "video", "Movie 2"
      | trim\.                                                  # iOS trimmed export: trim.4B2A…
      | rpreplay                                                # iOS screen recording
      | screen[ _-]?recording                                   # macOS/iOS screen recording
      | [\d\s._-]+$                                             # 20261128_181502, 1700000000
      | [0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-                    # UUID (AirDrop, Photos exports)
      | match-20\d\d-\d\d-\d\dt\d{6}-[0-9a-f]{6}                 # Vantage's iPhone camera
    )""",
    re.IGNORECASE | re.VERBOSE,
)
# What Vantage's iPhone camera names a match it records, by the UTC time it started and a short
# code: Match-2026-12-06T231500-4F2A9C.
_VANTAGE_CAMERA = re.compile(r"match-20\d\d-\d\d-\d\dt\d{6}-[0-9a-f]{6}", re.IGNORECASE)
# A date then a time, as in PXL_20261128_181502123, VID_20261128_181502, 20261128_181502 or
# with separators, as WhatsApp and some cameras write them: 2026-11-28 at 18.15.02.
_TIMESTAMP = re.compile(
    r"(20\d\d)[-_.]?(\d\d)[-_.]?(\d\d)(?:[ _T-]|\s+at\s+)?(\d{1,2})[.:_-]?(\d\d)[.:_-]?(\d\d)"
    r"(?:\s*([AaPp])[Mm])?"  # A 12-hour clock, as screen recordings write it: "at 10.05.12 PM".
)


# A code rather than a word: a four-digit zero-padded number (an offset or index such as 0500) or a
# number of nine or more digits (an ID or Unix time). People number their own videos too (Game_01,
# week-03, a date's 2026 05 01), so short counters, years and dates don't count.
_CODE = re.compile(r"0\d{3}|\d{9,}")


def _coded_slug(stem: str) -> bool:
    """A long name joined by underscores or dashes with a code in it was made by a tool or a
    dataset, not typed (indoor_doubles_fwuks_0500_long_mid_baseline read as a title), so it's
    named by the day and time, as camera names are."""
    if any(character.isspace() for character in stem):
        return False
    parts = [part for part in re.split(r"[_-]+", stem) if part]
    return len(parts) >= 4 and any(_CODE.fullmatch(part) for part in parts)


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
    year, month, day, hour, minute, second, half = match.groups()
    hour = int(hour)
    if half:  # 12 AM is midnight, 12 PM noon.
        if not 1 <= hour <= 12:
            return None
        hour = hour % 12 + (12 if half.lower() == "p" else 0)
    try:
        # The local wall-clock time the name shows; file names carry no time zone.
        when = datetime(  # noqa: DTZ001
            int(year), int(month), int(day), hour, int(minute), int(second)
        )
    except ValueError:
        return None
    if stem[:4].lower() == "pxl_" or _VANTAGE_CAMERA.match(stem):
        # Pixel phones and Vantage's camera name videos by the UTC time; the name is about the
        # local one.
        when = when.replace(tzinfo=UTC).astimezone().replace(tzinfo=None)
    return when


def game_name(filename: str, analyzed_at: datetime, recorded_at: datetime | None = None) -> str:
    """The name a new game gets from its video's file name (with or without a folder or suffix).
    A device name without a time in it is named from when the video was recorded, read from its
    metadata (`recorded_at`), else from when it was analyzed."""
    base = filename.replace("\\", "/").rsplit("/", 1)[-1]
    stem = base.rsplit(".", 1)[0] if "." in base.lstrip(".") else base
    return readable_name(stem, recorded_at or analyzed_at)


# iPhones store the local recording time with its UTC offset; most cameras and phones store a UTC
# `creation_time`. ffmpeg prints both when it reads a video.
_APPLE_DATE = re.compile(r"com\.apple\.quicktime\.creationdate\s*:\s*(\S+)")
_CREATION_TIME = re.compile(r"^\s*creation_time\s*:\s*(\S+)", re.MULTILINE)


def recorded_time(video: str | Path) -> datetime | None:
    """When a video was recorded, as the local wall-clock time, from its metadata; None when it
    doesn't say (or says something implausible, as the 1904/1970 zeros some exporters write)."""
    import subprocess

    from imageio_ffmpeg import get_ffmpeg_exe

    try:
        probe = subprocess.run(
            [get_ffmpeg_exe(), "-hide_banner", "-nostdin", "-i", str(video)],
            capture_output=True,
            text=True,
            # Metadata can hold bytes in other encodings (a title typed on an old camera); they
            # mustn't fail the upload, only go unread.
            errors="replace",
            timeout=15,
            check=False,
        )
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return None
    text = probe.stderr
    found = None
    apple = _APPLE_DATE.search(text)
    if apple:
        try:  # Where it was recorded, at the local time there.
            found = datetime.strptime(apple.group(1), "%Y-%m-%dT%H:%M:%S%z").replace(tzinfo=None)
        except ValueError:
            found = None
    if found is None:
        utc = _CREATION_TIME.search(text)
        if utc:
            try:
                found = datetime.fromisoformat(utc.group(1))
                found = found.astimezone().replace(tzinfo=None) if found.tzinfo else found
            except ValueError:
                found = None
    return found if found is not None and found.year >= 2000 else None


def _reads_as_camera_name(text: str) -> bool:
    """Whether a name, as written or as shown, is one a camera or a tool made rather than a title.
    Separators around it aren't part of it: "clip_" and "_video" are a bare "clip" and "video"."""
    core = text.strip(" _-")
    return not core or bool(_DEVICE_NAME.match(core)) or _coded_slug(core)


def _shown_name(stem: str) -> str | None:
    """How a name reads once shown, or None when a camera or a tool made it."""
    stem = " ".join(stem.split())  # A tab or a run of spaces reads as one space.
    if _reads_as_camera_name(stem):
        return None
    words = stem.replace("_", " ")
    if " " not in words.strip():
        words = words.replace("-", " ")
    name = re.sub(r"\s+", " ", words).strip()
    if name == name.lower():
        name = name[0].upper() + name[1:]
    return name[:MAX_LENGTH].rstrip()


def readable_name(stem: str, analyzed_at: datetime) -> str:
    """A game's name as shown: a device name becomes the day and time, anything else is kept,
    read as words. Names it already made come back unchanged."""
    name = _shown_name(stem)
    # A saved game keeps this name and the games list reads it again, so it's read until reading
    # changes nothing: "clip_" shows as "Clip", which reads as a camera's name, and cutting a long
    # name to MAX_LENGTH can drop the only space, after which its dashes read as spaces. A read
    # only drops separators, shortens the name or capitalizes it, so it settles in a few reads.
    for _ in range(MAX_LENGTH):
        if name is None:
            break
        again = _shown_name(name)
        if again == name:
            return name
        name = again
    return time_name(_recorded_at(" ".join(stem.split())) or analyzed_at)
