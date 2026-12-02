"""Vantage desktop/web app: one games library, analysis flow, and in-game coach."""

from __future__ import annotations

import argparse
import gzip
import json
import logging
import os
import re
import shutil
import sys
import threading
import webbrowser
from collections import OrderedDict
from contextlib import ExitStack
from datetime import UTC, datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any
from urllib.parse import parse_qs, urlsplit

from vantage.accounts import SESSION_SECONDS, SIGNED_OUT_ERROR, AccountError, AccountStore
from vantage.coach_engines import EngineError
from vantage.coach_evidence import CLEAN_VIDEO_NAMES, EvidenceError
from vantage.coaching import build_report, validate_stats
from vantage.coaching_ai import answer_question, configuration
from vantage.coaching_jobs import AnalysisJobs, library_id, size_label
from vantage.coaching_video import PlaybackCache
from vantage.game_names import readable_name
from vantage.live_overlay import (
    OverlayUnavailable,
    build_overlay,
    overlay_key,
    pack_overlay,
    save_overlay,
    saved_overlay,
)
from vantage.replay import ReplayUnavailable, build_replay, demo_replay
from vantage.video_coach import CoachService, SessionUnavailable

LOGGER = logging.getLogger(__name__)
WEB_ROOT = Path(__file__).with_name("web")
MAX_BODY = 2 * 1024 * 1024
# Pages the browser app draws itself; each serves index.html.
APP_ROUTE = re.compile(
    r"(?:/games(?:/(?:[0-9a-f]{20}|sample)(?:/coaching|/replay)?)?|/sign-in|/create-account|/account)/?"
)
ACCOUNT_ACTIONS = ("create", "sign-in", "sign-out", "profile", "password")
STATIC_FILES = {
    "/": ("index.html", "text/html; charset=utf-8"),
    "/app.css": ("app.css", "text/css; charset=utf-8"),
    "/fonts.css": ("fonts.css", "text/css; charset=utf-8"),
    "/app.js": ("app.js", "text/javascript; charset=utf-8"),
    "/api.js": ("api.js", "text/javascript; charset=utf-8"),
    "/replay.js": ("replay.js", "text/javascript; charset=utf-8"),
    "/overlay.js": ("overlay.js", "text/javascript; charset=utf-8"),
    "/theme.js": ("theme.js", "text/javascript; charset=utf-8"),
    "/favicon.svg": ("favicon.svg", "image/svg+xml"),
    "/apple-touch-icon.png": ("apple-touch-icon.png", "image/png"),
    "/icon-192.png": ("icon-192.png", "image/png"),
    "/icon-512.png": ("icon-512.png", "image/png"),
    "/manifest.webmanifest": ("manifest.webmanifest", "application/manifest+json"),
    "/fonts/bricolage-grotesque-variable.woff2": (
        "fonts/bricolage-grotesque-variable.woff2",
        "font/woff2",
    ),
    "/fonts/ibm-plex-sans-variable.woff2": ("fonts/ibm-plex-sans-variable.woff2", "font/woff2"),
    "/fonts/ibm-plex-mono-regular.woff2": ("fonts/ibm-plex-mono-regular.woff2", "font/woff2"),
    "/fonts/ibm-plex-mono-medium.woff2": ("fonts/ibm-plex-mono-medium.woff2", "font/woff2"),
}


def decode_json(raw: bytes):
    def reject_constant(value):
        raise ValueError("JSON numbers must be finite.")

    try:
        return json.loads(raw, parse_constant=reject_constant)
    except (UnicodeDecodeError, json.JSONDecodeError, RecursionError) as exc:
        raise ValueError("Choose a valid stats.json exported by Vantage.") from exc


def _accepts_gzip(header: str) -> bool:
    """Whether an Accept-Encoding header takes gzip: named (gzip, or its old alias x-gzip) with a
    nonzero q, or only covered by * with a nonzero q. A coding named outright overrides * (RFC
    9110 12.5.3), so "gzip;q=0, *" refuses it."""
    named: float | None = None
    wildcard: float | None = None
    for part in header.split(","):
        name, *params = [item.strip() for item in part.split(";")]
        name = name.lower()
        if name not in ("gzip", "x-gzip", "*"):
            continue
        quality = 1.0
        for param in params:
            key, _, value = param.partition("=")
            if key.strip().lower() == "q":
                try:
                    quality = float(value)
                except ValueError:
                    quality = 0.0
        if name == "*":
            wildcard = quality if wildcard is None else max(wildcard, quality)
        else:
            named = quality if named is None else max(named, quality)
    chosen = named if named is not None else wildcard
    return chosen is not None and chosen > 0


def read_stats_document(path: Path):
    """A run's stats.json as saved, every field (read_stats keeps only the measurements)."""
    with path.open("rb") as stream:
        raw = stream.read(MAX_BODY + 1)
    if len(raw) > MAX_BODY:
        raise ValueError("Statistics file exceeds the 2 MB limit.")
    return decode_json(raw)


def read_stats(path: Path):
    return validate_stats(read_stats_document(path))


class SessionLibrary:
    """Read only completed runs in the selected directory and its direct children."""

    def __init__(self, root: Path):
        self.root = root.resolve()
        self.overlays = OverlayStore()

    def _inside(self, path: Path) -> bool:
        return path.resolve().is_relative_to(self.root)

    def directories(self):
        if not self.root.is_dir():
            return {}
        candidates = [self.root]
        candidates.extend(
            sorted(p for p in self.root.iterdir() if p.is_dir() and not p.name.startswith("."))
        )
        return {
            library_id(self.root, p): p
            for p in candidates
            if self._inside(p) and (p / "stats.json").is_file() and self._inside(p / "stats.json")
        }

    def list_sessions(self):
        sessions, errors = [], []
        for session_id, directory in self.directories().items():
            try:
                stats_path = directory / "stats.json"
                stats = read_stats(stats_path)
                quality = stats["quality"]
                supported = quality["status"] != "insufficient_evidence"
                # List cards use saved metadata only: never decode or transcode every video.
                has_video = any(
                    self._media_file(directory, name)
                    for name in (*CLEAN_VIDEO_NAMES, "annotated.mp4")
                )
                thumbnail = self._media_file(directory, "thumbnail.png")
                coach_file = directory / ".coach" / "analysis.json"
                has_coach_review = False
                coach_next_focus = None
                if coach_file.is_file() and self._inside(coach_file):
                    try:
                        coach_raw = coach_file.read_bytes()
                        if len(coach_raw) <= MAX_BODY:
                            coach_doc = decode_json(coach_raw)
                            analysis_obj = (
                                coach_doc.get("analysis") if isinstance(coach_doc, dict) else None
                            )
                            if isinstance(analysis_obj, dict):
                                has_coach_review = True
                                nf = analysis_obj.get("next_focus")
                                if isinstance(nf, str) and nf.strip():
                                    coach_next_focus = nf.strip()[:240]
                    except (OSError, ValueError):
                        pass
                sessions.append(
                    {
                        "id": session_id,
                        "name": _game_name(stats, directory, stats_path),
                        "is_demo": stats.get("synthetic", False),
                        "duration_s": stats["video"]["duration_s"],
                        # This is the analysis file's timestamp, not when the match was played.
                        "analyzed_at": datetime.fromtimestamp(
                            stats_path.stat().st_mtime, UTC
                        ).isoformat(),
                        "quality": {
                            "status": quality["status"],
                            "coverage": quality["ball_detection_coverage"],
                        },
                        "rally_count": stats["rally_count"] if supported else None,
                        "shot_count": stats["shot_count"] if supported else None,
                        "has_video": has_video,
                        "has_coach_review": has_coach_review,
                        "coach_next_focus": coach_next_focus,
                        "thumbnail_url": f"/media/{session_id}/thumbnail.png"
                        if thumbnail
                        else None,
                    }
                )
            except (OSError, ValueError):
                errors.append(f"Could not load {directory.name}: check its stats.json export.")
        sessions.sort(key=lambda session: (session["analyzed_at"], session["id"]), reverse=True)
        return {"sessions": sessions, "errors": errors}

    def _media_file(self, directory: Path, name: str):
        path = directory / name
        return path if path.is_file() and self._inside(path) else None

    def playback(self, directory: Path, stats=None, *, build=True):
        """(video name, live overlay) for a saved game: its own recording, sound and all, with the
        overlay drawn over it, when the run has the very video it analyzed (source.mp4 from an
        upload, prepared.mp4 from the command line) and its overlay can be had; else
        annotated.mp4, whose overlay is burnt in (older games, command-line runs); else the
        recording without an overlay, or (None, False). `stats` is stats.json's document, if
        already read; with build=False an overlay not saved yet counts as unavailable."""
        clean = next(
            (name for name in CLEAN_VIDEO_NAMES if self._media_file(directory, name)), None
        )
        if clean and self._media_file(directory, "tracks.jsonl"):
            try:
                if stats is None:
                    stats = read_stats_document(directory / "stats.json")
                source = stats.get("source") if isinstance(stats, dict) else None
                size = source.get("size_bytes") if isinstance(source, dict) else None
                # A command-line run into a folder that kept an earlier prepared.mp4 analyzed
                # another video: its boxes would land on the wrong frames.
                if (size is None or size == (directory / clean).stat().st_size) and (
                    self.overlays.get(directory, stats, build=build) is not None
                ):
                    return clean, True
            except (OSError, ValueError):  # OverlayUnavailable is a ValueError
                pass
        if self._media_file(directory, "annotated.mp4"):
            return "annotated.mp4", False
        return clean, False

    def videos(self):
        """The annotated videos games still play, which browser playback copies are made from.
        A game whose overlay isn't saved yet keeps its copy: it's built when the game is opened,
        and the copy goes at a later start."""
        return [
            directory / "annotated.mp4"
            for directory in self.directories().values()
            if self.playback(directory, build=False)[0] == "annotated.mp4"
        ]

    def media(self, session_id: str, name: str):
        if name not in (
            *CLEAN_VIDEO_NAMES,
            "annotated.mp4",
            "landing_heatmap.png",
            "thumbnail.png",
        ):
            return None
        directory = self.directories().get(session_id)
        if directory is None:
            return None
        return self._media_file(directory, name)

    def rename(self, session_id: str, name):
        """Give a saved game a name of the player's own; an empty name goes back to the automatic one.
        Returns the name it now shows, or None when there's no such game."""
        directory = self.directories().get(session_id)
        if directory is None:
            return None
        if not isinstance(name, str) or any(ord(c) < 32 or ord(c) == 127 for c in name):
            raise ValueError("Enter a name without line breaks or control characters.")
        name = " ".join(name.split())
        if len(name) > MAX_NAME:
            raise ValueError(f"Use a name of {MAX_NAME} characters or fewer.")
        target = directory / NAME_FILE
        if not self._inside(target.parent):
            return None
        if name:
            # A fresh, exclusively created file, so a planted link can't send the write elsewhere;
            # os.replace swaps a link at name.json itself rather than writing through it.
            import tempfile  # Here, not only at the top: nothing else in the module may need it.

            handle, staged = tempfile.mkstemp(prefix=f".{NAME_FILE}.", dir=directory)
            try:
                with os.fdopen(handle, "w") as stream:
                    stream.write(json.dumps({"name": name}) + "\n")
                os.replace(staged, target)
            except BaseException:
                Path(staged).unlink(missing_ok=True)
                raise
        else:
            target.unlink(missing_ok=True)
        stats_path = directory / "stats.json"
        return _game_name(read_stats(stats_path), directory, stats_path)

    def delete(self, session_id: str) -> bool:
        """Remove a saved game's folder (its video, analysis and coaching) from the library, as the
        iPhone's Delete does. False when there's no such game."""
        directory = self.directories().get(session_id)
        if directory is None or directory.is_symlink() or not self._inside(directory):
            return False
        if directory.resolve() == self.root:
            raise ValueError(
                "This game is the library folder itself, so Vantage won't delete it. "
                "Delete the folder yourself, or start Vantage with the folder that contains it."
            )
        shutil.rmtree(directory)
        return True

    def session(self, session_id: str):
        directory = self.directories().get(session_id)
        if directory is None:
            return None
        document = read_stats_document(directory / "stats.json")
        stats = validate_stats(document)
        video, overlay = self.playback(directory, document)
        if video == "annotated.mp4":
            video = "playback.mp4"
        heatmap = self.media(session_id, "landing_heatmap.png")
        return {
            "id": session_id,
            "name": _game_name(stats, directory, directory / "stats.json"),
            "is_demo": stats.get("synthetic", False),
            "stats": stats,
            "video_url": f"/media/{session_id}/{video}" if video else None,
            # Boxes, the ball's trail and bounce calls for web/overlay.js to draw over the video.
            "overlay_url": f"/api/sessions/{session_id}/overlay" if overlay else None,
            "heatmap_url": f"/media/{session_id}/landing_heatmap.png" if heatmap else None,
        }


# A name the player chose, kept beside the analysis rather than in stats.json: changing stats.json
# would invalidate the AI coach's evidence and reviews, which are tied to its exact contents.
NAME_FILE = "name.json"
MAX_NAME = 120


def _chosen_name(directory: Path) -> str | None:
    path = directory / NAME_FILE
    if path.is_symlink():  # The server only ever writes a plain file here.
        return None
    try:
        name = json.loads(path.read_text())["name"]
    except (OSError, ValueError, KeyError, TypeError):
        return None
    return name if isinstance(name, str) and name.strip() else None


def _game_name(stats, directory: Path, stats_path: Path) -> str:
    """The name a saved game shows: the one its player chose, else its stored name (or its
    folder's, without the upload ID) read the way new uploads are named, so camera file names
    from before read well too."""
    chosen = _chosen_name(directory)
    if chosen:
        return chosen
    stored = stats.get("session_name") or re.sub(r"-[0-9a-f]{8}$", "", directory.name)
    # When the game was analyzed, in this computer's time zone.
    analyzed_at = datetime.fromtimestamp(stats_path.stat().st_mtime, UTC).astimezone()
    return readable_name(stored, analyzed_at)


class ReplayCache:
    """Build each saved game's 3-D replay once; rebuild when its analysis files change."""

    INPUTS = ("stats.json", "calibration.json", "tracks.jsonl", "events.jsonl")

    def __init__(self, library: SessionLibrary, limit: int = 6):
        self._library, self._limit = library, limit
        self._entries: OrderedDict[tuple[str, tuple[tuple[int, int] | None, ...]], dict] = (
            OrderedDict()
        )
        self._lock = threading.Lock()

    def get(self, session_id: str) -> dict | None:
        directory = self._library.directories().get(session_id)
        if directory is None:
            return None
        signature: list[tuple[int, int] | None] = []
        for name in self.INPUTS:
            path = directory / name
            if not path.exists():
                signature.append(None)
                continue
            if not self._library._inside(path):
                raise ReplayUnavailable("This game's analysis files are outside your library.")
            info = path.stat()
            signature.append((info.st_size, info.st_mtime_ns))
        key = (session_id, tuple(signature))
        with self._lock:
            if key in self._entries:
                self._entries.move_to_end(key)
                return self._entries[key]
        replay = build_replay(directory)
        with self._lock:
            self._entries[key] = replay
            while len(self._entries) > self._limit:
                self._entries.popitem(last=False)
        return replay


class OverlayStore:
    """Each saved game's live overlay, kept beside its analysis as overlay.json.gz: the analysis
    writes it, and a game analyzed before that has it built here, once, when it's first opened,
    and saved. A game whose overlay can't be built (its tracking data cut short, unreadable or
    too large) is remembered as such until its files change, so it isn't read on every request."""

    def __init__(self, limit: int = 64):
        self._failures: OrderedDict[tuple[str, Any, tuple[Any, ...]], str] = OrderedDict()
        self._limit = limit
        self._lock = threading.Lock()

    def get(self, directory: Path, stats=None, *, build=True):
        """The overlay, packed (gzipped JSON); None if it isn't saved and build is False. Raises
        OverlayUnavailable when it can't be built."""
        directory = Path(directory)
        try:
            if stats is None:
                stats = read_stats_document(directory / "stats.json")
            key = overlay_key(directory, stats)
        except (OSError, ValueError, KeyError, TypeError) as exc:
            raise OverlayUnavailable("This game has no saved tracking data to draw.") from exc
        packed = saved_overlay(directory, key)
        if packed is not None or not build:
            return packed
        failure = (str(directory), key["inputs"], tuple(key["tracks"]))
        # One build at a time: a second request for the same game finds it saved.
        with self._lock:
            if failure in self._failures:
                raise OverlayUnavailable(self._failures[failure])
            packed = saved_overlay(directory, key)
            if packed is not None:
                return packed
            try:
                packed = pack_overlay(build_overlay(directory, stats))
            except OverlayUnavailable as exc:
                self._failures[failure] = str(exc)
                while len(self._failures) > self._limit:
                    self._failures.popitem(last=False)
                raise
            try:
                save_overlay(directory, packed, key)
            except OSError:  # A read-only library still gets its overlay, built each time.
                LOGGER.warning("Could not save the overlay beside %s", directory.name)
            return packed


class CoachingServer(ThreadingHTTPServer):
    daemon_threads = True

    def _prepare_playback(self, run_dir: Path):
        """Get a just-analyzed game ready to play while its analysis finishes: check the live
        overlay its analysis saved (building it if it somehow hasn't), or convert its annotated
        video for the browser if that's what it plays."""
        video, _ = self.library.playback(run_dir)
        if video == "annotated.mp4":
            self.playback.get(run_dir / "annotated.mp4")

    def __init__(self, address, runs_dir: Path):
        self._resources = ExitStack()
        self.library = SessionLibrary(runs_dir)
        self.accounts = AccountStore(self.library.root)
        self.replays = ReplayCache(self.library)
        try:
            super().__init__(address, CoachingHandler)
            # Kept with the library, so a restart doesn't convert every game's video again;
            # copies of games that were deleted or re-analyzed meanwhile are removed.
            self.playback = PlaybackCache(self.library.root / ".vantage" / "playback")
            self.playback.prune(self.library.videos())
            self.jobs = AnalysisJobs(self.library.root, prepare_playback=self._prepare_playback)
            self._resources.callback(self.jobs.close)
            self.coach = CoachService(self.library)
            self._resources.callback(self.coach.close)
        except BaseException:
            self.server_close()
            raise

    def server_close(self):
        # Release every acquired resource, even if startup or another cleanup fails.
        try:
            self._resources.close()
        finally:
            super().server_close()


class CoachingHandler(BaseHTTPRequestHandler):
    server: CoachingServer
    server_version = "VantageApp/1"

    def setup(self):
        super().setup()
        self.connection.settimeout(40)

    def log_message(self, fmt, *args):
        # Do not log session paths, questions or provider responses.
        pass

    def end_headers(self):
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Cache-Control", "no-store")
        self.send_header(
            "Content-Security-Policy",
            "default-src 'self'; script-src 'self'; style-src 'self'; "
            "img-src 'self' blob: data:; media-src 'self' blob:; connect-src 'self'; "
            "object-src 'none'; base-uri 'none'; frame-ancestors 'none'; form-action 'self'",
        )
        super().end_headers()

    def _local_request(self):
        port = self.server.server_port
        allowed_hosts = {f"127.0.0.1:{port}", f"localhost:{port}"}
        if self.headers.get("Host") not in allowed_hosts:
            self._json({"error": "Open this workspace using its localhost address."}, 403)
            return False
        origin = self.headers.get("Origin")
        if (
            origin and origin not in {f"http://{host}" for host in allowed_hosts}
        ) or self.headers.get("Sec-Fetch-Site") == "cross-site":
            self._json({"error": "Cross-origin requests are not allowed."}, 403)
            return False
        return True

    def _json(self, body, status=200, headers=None):
        data = json.dumps(body, allow_nan=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        for name, value in (headers or {}).items():
            self.send_header(name, value)
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)

    def _file(self, path, content_type, ranges=False, status=200):
        size = path.stat().st_size
        start, end = 0, size - 1
        requested = self.headers.get("Range") if ranges else None
        if requested:
            match = re.fullmatch(r"bytes=(\d*)-(\d*)", requested)
            try:
                if match is None or not any(match.groups()):
                    raise ValueError
                a, b = match.groups()
                if a:
                    start = int(a)
                    end = min(int(b), size - 1) if b else size - 1
                else:
                    length = int(b)
                    if length <= 0:
                        raise ValueError
                    start = max(0, size - length)
                if not 0 <= start <= end < size:
                    raise ValueError
            except ValueError:
                self.send_response(416)
                self.send_header("Content-Range", f"bytes */{size}")
                self.send_header("Content-Length", "0")
                self.end_headers()
                return
            status = 206
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(max(0, end - start + 1)))
        if ranges:
            self.send_header("Accept-Ranges", "bytes")
        if status == 206:
            self.send_header("Content-Range", f"bytes {start}-{end}/{size}")
        self.end_headers()
        if self.command == "HEAD":
            return
        with path.open("rb") as stream:
            stream.seek(start)
            remaining = end - start + 1
            while remaining > 0:
                chunk = stream.read(min(64 * 1024, remaining))
                if not chunk:
                    break
                self.wfile.write(chunk)
                remaining -= len(chunk)

    def _cookie_name(self):
        # Browsers share cookies across ports, so each server's session has its own name.
        return f"vantage_session_{self.server.server_port}"

    def _token(self):
        # Split by hand: other apps on localhost can set cookies that SimpleCookie rejects,
        # and it then drops every cookie after them, including this one.
        for part in self.headers.get("Cookie", "").split(";"):
            name, _, value = part.strip().partition("=")
            if name == self._cookie_name():
                return value or None
        return None

    def _session_cookie(self, token):
        return (
            f"{self._cookie_name()}={token or ''}; Path=/; HttpOnly; SameSite=Strict; "
            f"Max-Age={SESSION_SECONDS if token else 0}"
        )

    def _signed_in(self):
        """Games, media and coaching need a signed-in session; otherwise answer 401."""
        try:
            if self.server.accounts.account_for(self._token()):
                return True
            self._json({"error": SIGNED_OUT_ERROR, "code": "signed_out"}, 401)
        except AccountError as exc:
            self._json({"error": str(exc)}, exc.status)
        return False

    def do_HEAD(self):
        self.do_GET()

    def do_GET(self):
        if not self._local_request():
            return None
        parsed = urlsplit(self.path)
        path = parsed.path
        query = parse_qs(parsed.query)
        try:
            if path in STATIC_FILES:
                filename, content_type = STATIC_FILES[path]
                return self._file(WEB_ROOT / filename, content_type)
            if APP_ROUTE.fullmatch(path):
                return self._file(WEB_ROOT / "index.html", "text/html; charset=utf-8")
            if path == "/api/account":
                return self._json(self.server.accounts.status(self._token()))
            if path.startswith(("/api/", "/media/")) and not self._signed_in():
                return None
            if path == "/api/config":
                return self._json(
                    {
                        **configuration(),
                        **self.server.jobs.config(),
                        "coach": self.server.coach.config(),
                    }
                )
            if path.startswith("/api/coach/") and len(path.split("/")) == 4:
                return self._coach(path.split("/"))
            if path.startswith("/api/analysis/"):
                parts = path.split("/")
                if len(parts) == 4:
                    job = self.server.jobs.get(parts[3])
                    if job:
                        return self._json(job)
                elif len(parts) == 5 and parts[4] == "preview":
                    at_raw = query.get("at", [None])[0]
                    if at_raw is not None:
                        try:
                            at_s = float(at_raw)
                        except ValueError:
                            return self._json({"error": "Preview timestamp must be a number."}, 400)
                        preview = self.server.jobs.preview_at(parts[3], at_s)
                    else:
                        preview = self.server.jobs.preview(parts[3])
                    if preview:
                        return self._file(preview, "image/png")
                return self._json(
                    {"error": "This analysis is unavailable. Upload the video again."}, 404
                )
            if path == "/api/sessions":
                return self._json(self.server.library.list_sessions())
            if path == "/api/demo":
                stats = read_stats(WEB_ROOT / "demo-stats.json")
                return self._json(
                    {
                        "id": "demo",
                        "name": "Sample game",
                        "is_demo": True,
                        "stats": stats,
                        "video_url": None,
                        "heatmap_url": None,
                    }
                )
            if path == "/api/demo/replay":
                return self._json(demo_replay(read_stats(WEB_ROOT / "demo-stats.json")))
            parts = path.split("/")
            if len(parts) == 5 and path.startswith("/api/sessions/") and parts[4] == "replay":
                return self._replay(parts[3])
            if len(parts) == 5 and path.startswith("/api/sessions/") and parts[4] == "overlay":
                return self._overlay(parts[3])
            if path.startswith("/api/sessions/"):
                session = self.server.library.session(path.removeprefix("/api/sessions/"))
                if session:
                    return self._json(session)
            if path.startswith("/media/"):
                parts = path.split("/")
                if len(parts) == 5 and parts[3] == "coach":
                    frame = self.server.coach.frame_path(parts[2], parts[4])
                    if frame:
                        return self._file(frame, "image/jpeg")
                elif len(parts) == 4:
                    if parts[3] == "playback.mp4":
                        original = self.server.library.media(parts[2], "annotated.mp4")
                        media = self.server.playback.get(original) if original else None
                    else:
                        media = self.server.library.media(parts[2], parts[3])
                    if media:
                        return self._file(
                            media,
                            "image/png" if media.suffix == ".png" else "video/mp4",
                            ranges=True,
                        )
            if not path.startswith(("/api/", "/media/")):
                # A mistyped or old link opens the app, still as a 404, so it can say "This game
                # link is not valid" with a way back to Games instead of showing JSON.
                return self._file(WEB_ROOT / "index.html", "text/html; charset=utf-8", status=404)
            self._json({"error": "This session or file is unavailable."}, 404)
        except (BrokenPipeError, ConnectionResetError):
            pass
        except AccountError as exc:
            self._json({"error": str(exc)}, exc.status)
        except (OSError, ValueError):
            self._json({"error": "Unable to load this session. Check its stats.json export."}, 400)
        except RuntimeError:
            self._json(
                {
                    "error": "This game's video couldn't be prepared for playback. Check that "
                    "this computer has free disk space, then reload the page."
                },
                503,
            )

    def do_POST(self):
        if not self._local_request():
            return None
        path = urlsplit(self.path).path
        if path.startswith("/api/account/"):
            return self._account_action(path.removeprefix("/api/account/"))
        if not self._signed_in():
            return None
        if path == "/api/analysis":
            return self._upload_video()
        parts = path.split("/")
        job_action = (
            len(parts) == 5
            and parts[1:3] == ["api", "analysis"]
            and parts[4] in ("start", "cancel")
        )
        coach_action = (
            len(parts) == 5
            and parts[1:3] == ["api", "coach"]
            and parts[4] in ("analyze", "cancel", "chat")
        )
        rename_action = len(parts) == 5 and parts[1:3] == ["api", "sessions"] and parts[4] == "name"
        delete_action = (
            len(parts) == 5 and parts[1:3] == ["api", "sessions"] and parts[4] == "delete"
        )
        if (
            path not in ("/api/session", "/api/report", "/api/chat")
            and not job_action
            and not coach_action
            and not rename_action
            and not delete_action
        ):
            return self._json({"error": "Unknown endpoint."}, 404)
        if self.headers.get("Content-Type", "").split(";")[0].strip() != "application/json":
            return self._json({"error": "Send application/json."}, 415)
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if not 0 < length <= MAX_BODY:
                return self._json({"error": "Request must be between 1 byte and 2 MB."}, 413)
            body = decode_json(self.rfile.read(length))
            if not isinstance(body, dict):
                raise ValueError("Request must be a JSON object.")
            if coach_action:
                return self._coach(parts, body)
            if rename_action:
                name = self.server.library.rename(parts[3], body.get("name"))
                if name is None:
                    return self._json({"error": "This game is unavailable."}, 404)
                return self._json({"name": name})
            if delete_action:
                if not self.server.library.delete(parts[3]):
                    return self._json({"error": "This game is unavailable."}, 404)
                return self._json({"deleted": True})
            if job_action:
                if self.server.jobs.get(parts[3]) is None:
                    return self._json(
                        {"error": "This analysis is unavailable. Upload the video again."}, 404
                    )
                if parts[4] == "cancel":
                    return self._json(self.server.jobs.cancel(parts[3]))
                return self._json(
                    self.server.jobs.start(
                        parts[3], body.get("corners"), body.get("synthetic", False)
                    ),
                    202,
                )
            stats = validate_stats(body.get("stats"))
            focus = body.get("focus", "consistency")
            if focus not in ("consistency", "placement", "review"):
                raise ValueError("Choose consistency, placement or review as your focus.")
            if path == "/api/session":
                name = body.get("name", "Imported session")
                if not isinstance(name, str) or not name.strip() or len(name) > 200:
                    raise ValueError("Session name must be between 1 and 200 characters.")
                session_id = build_report(stats, focus)["session_id"]
                return self._json(
                    {
                        "id": session_id,
                        "name": name.strip(),
                        "is_demo": stats.get("synthetic", False),
                        "stats": stats,
                        "video_url": None,
                        "heatmap_url": None,
                    }
                )
            report = build_report(stats, focus)
            if path == "/api/report":
                return self._json(report)
            use_ai = body.get("use_ai", False)
            if not isinstance(use_ai, bool):
                raise ValueError("use_ai must be true or false.")
            return self._json(
                answer_question(report, body.get("message"), body.get("history", []), use_ai)
            )
        except (BrokenPipeError, ConnectionResetError):
            pass
        except (ValueError, RecursionError) as exc:
            self._json(
                {"error": str(exc) if isinstance(exc, ValueError) else "JSON nesting is too deep."},
                400,
            )
        except Exception:  # noqa: BLE001 - last-resort 500, deliberately unlogged
            # Keep imported data, local paths and provider credentials out of errors.
            self._json({"error": "Coaching is temporarily unavailable. Please try again."}, 500)

    def _account_action(self, action):
        """POST /api/account/<action>: create, sign in, sign out, edit profile, change password."""
        if action not in ACCOUNT_ACTIONS:
            return self._json({"error": "Unknown endpoint."}, 404)
        if self.headers.get("Content-Type", "").split(";")[0].strip() != "application/json":
            return self._json({"error": "Send application/json."}, 415)
        try:
            length = int(self.headers.get("Content-Length", "0"))
            if not 0 < length <= MAX_BODY:
                return self._json({"error": "Request must be between 1 byte and 2 MB."}, 413)
            body = decode_json(self.rfile.read(length))
            if not isinstance(body, dict):
                raise ValueError("Request must be a JSON object.")
            accounts, token = self.server.accounts, self._token()
            if action == "sign-out":
                accounts.sign_out(token)
                return self._json(
                    {"signed_out": True}, headers={"Set-Cookie": self._session_cookie(None)}
                )
            if action == "profile":
                account = accounts.update_profile(token, body.get("name"), body.get("email"))
                return self._json({"account": account})
            if action == "password":
                account = accounts.change_password(
                    token, body.get("current_password"), body.get("new_password")
                )
                return self._json({"account": account})
            if action == "create":
                account, token = accounts.create(
                    body.get("name"), body.get("email"), body.get("password")
                )
            else:
                account, token = accounts.sign_in(body.get("email"), body.get("password"))
            return self._json(
                {"account": account},
                201 if action == "create" else 200,
                headers={"Set-Cookie": self._session_cookie(token)},
            )
        except (BrokenPipeError, ConnectionResetError):
            pass
        except AccountError as exc:
            error = {"error": str(exc)}
            if exc.field:
                error["field"] = exc.field
            if exc.code:
                error["code"] = exc.code
            self._json(error, exc.status)
        except (ValueError, RecursionError):
            self._json({"error": "Send a valid JSON object."}, 400)
        except Exception:  # noqa: BLE001 - last-resort 500, deliberately unlogged
            # Keep passwords, emails and local paths out of errors.
            self._json({"error": "Your account is temporarily unavailable. Please try again."}, 500)

    def _replay(self, session_id):
        try:
            replay = self.server.replays.get(session_id)
        except ReplayUnavailable as exc:
            return self._json({"error": str(exc)}, 422)
        if replay is None:
            return self._json({"error": "This game is unavailable for a 3D replay."}, 404)
        return self._json(replay)

    def _overlay(self, session_id):
        directory = self.server.library.directories().get(session_id)
        if directory is None:
            return self._json({"error": "This game is unavailable."}, 404)
        try:
            packed = self.server.library.overlays.get(directory)
        except OverlayUnavailable as exc:
            return self._json({"error": str(exc)}, 422)
        compressed = _accepts_gzip(self.headers.get("Accept-Encoding", ""))
        data = packed if compressed else gzip.decompress(packed)
        self.send_response(200)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Vary", "Accept-Encoding")
        if compressed:
            self.send_header("Content-Encoding", "gzip")
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)
        return None

    def _coach(self, parts, body=None):
        """GET /api/coach/<sid> and POST /api/coach/<sid>/<action>, with deliberate, safe errors."""
        coach, session_id = self.server.coach, parts[3]
        try:
            if body is None:
                return self._json(coach.status(session_id))
            if parts[4] == "analyze":
                return self._json(
                    coach.analyze(
                        session_id,
                        engine=body.get("engine"),
                        player=body.get("player"),
                        force=body.get("force", False),
                    ),
                    202,
                )
            if parts[4] == "cancel":
                return self._json(coach.cancel(session_id))
            return self._json(
                coach.chat(
                    session_id,
                    engine=body.get("engine"),
                    message=body.get("message"),
                    history=body.get("history"),
                    at_s=body.get("at_s"),
                    player=body.get("player"),
                )
            )
        except (BrokenPipeError, ConnectionResetError):
            pass
        except SessionUnavailable:
            # Demo and imported games have no saved run on this server.
            self._json({"error": "This game isn't available for AI coaching."}, 404)
        except EvidenceError as exc:
            self._json({"error": str(exc)}, 422)
        except ValueError as exc:
            self._json({"error": str(exc)}, 400)
        except EngineError as exc:
            self._json({"error": str(exc)}, 503)
        except Exception:  # noqa: BLE001 - last-resort 500, deliberately unlogged
            # Keep local paths, prompts and provider output out of errors.
            self._json(
                {"error": "Your AI coach is temporarily unavailable. Please try again."}, 500
            )

    def _upload_video(self):
        if self.headers.get("Content-Type", "").split(";")[0].strip() != "application/octet-stream":
            return self._json({"error": "Send the video as application/octet-stream."}, 415)
        try:
            length = int(self.headers.get("Content-Length", "0"))
            config = self.server.jobs.config()
            if not 0 < length <= config["max_upload_bytes"]:
                limit = size_label(config["max_upload_bytes"])
                return self._json({"error": f"Choose a video between 1 byte and {limit}."}, 413)
            if not config["analysis_available"]:
                return self._json(
                    {"error": config.get("analysis_error", "Video analysis is not configured.")},
                    503,
                )
            query = parse_qs(urlsplit(self.path).query, max_num_fields=3)
            name = query.get("name", [""])[0]
            job = self.server.jobs.create_upload(name, self.rfile, length)
            return self._json(job, 202)
        except (BrokenPipeError, ConnectionResetError):
            pass
        except ValueError as exc:
            self._json({"error": str(exc)}, 400)
        except (OSError, TimeoutError):
            self._json(
                {"error": "The upload could not be saved. Check free disk space and try again."},
                400,
            )
        except Exception:  # noqa: BLE001 - last-resort 500, deliberately unlogged
            self._json({"error": "Could not start video analysis. Please try again."}, 500)


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="Open Vantage's desktop/web app: Games, analysis, and coaching."
    )
    parser.add_argument(
        "--runs-dir",
        type=Path,
        default=Path("output"),
        help="Completed run directory or directory of runs (default: output).",
    )
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--open", action="store_true", help="Open Vantage in your default browser.")
    parser.add_argument(
        "--reset-account",
        action="store_true",
        help="Remove this library's account so you can create a new one, then exit. "
        "Games are kept.",
    )
    args = parser.parse_args(argv)
    if not 0 <= args.port <= 65535:
        parser.error("--port must be between 0 and 65535")
    if args.reset_account:
        store = AccountStore(args.runs_dir.resolve())
        existed = store.path.exists()
        email = store.reset()
        if email:
            print(
                f"Removed the account for {email}. Your games are unchanged. Start Vantage to "
                "create a new account."
            )
        elif existed:
            print(
                "Removed an unreadable account file. Your games are unchanged. Start Vantage to "
                "create a new account."
            )
        else:
            print(f"{args.runs_dir.resolve()} has no account. Start Vantage to create one.")
        return 0
    try:
        server = CoachingServer(("127.0.0.1", args.port), args.runs_dir)
    except OSError as exc:
        print(f"Could not start Vantage: {exc}. Try a different --port.", file=sys.stderr)
        return 1
    url = f"http://127.0.0.1:{server.server_port}/games"
    print(
        f"Vantage: {url}\nReading completed games from {args.runs_dir.resolve()}\n"
        "Sign in, or create your account, in the browser. Press Ctrl+C to stop.",
        flush=True,
    )
    try:
        if args.open:
            webbrowser.open(url)
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
