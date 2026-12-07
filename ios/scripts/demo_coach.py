"""Connect an installed Debug simulator build to Vantage's local coach.

The coach answers with the ChatGPT plan the Mac's Codex CLI is signed in with
(VANTAGE_CHAT_PROVIDER=codex). It never uses an OpenAI API key or another provider.
"""

import argparse
import json
import os
import secrets
import signal
import tempfile
from pathlib import Path

from vantage.coach_engines import CodexPlanEngine
from vantage.coaching_ai import configuration
from vantage.coaching_server import CoachingServer


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "data_container", type=Path, help="simctl get_app_container <device> <bundle> data"
    )
    args = parser.parse_args()
    support = args.data_container / "Library"
    if not support.is_dir():
        parser.error("Choose the installed simulator app's data container.")
    os.environ["VANTAGE_CHAT_PROVIDER"] = "codex"
    if not configuration()["ai_available"]:
        parser.error(CodexPlanEngine().status()["detail"] or "Sign in to Codex with ChatGPT.")
    folder = support / "Application Support" / "VantageDemoCoach"
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    settings = folder / "session.json"
    # A service manager stops the helper with SIGTERM: remove the app's setting as Ctrl-C does.
    signal.signal(signal.SIGTERM, signal.default_int_handler)
    with (
        tempfile.TemporaryDirectory(prefix="vantage-demo-") as library,
        CoachingServer(("127.0.0.1", 0), Path(library)) as server,
    ):
        _, token = server.accounts.create("Demo", "demo@example.com", secrets.token_urlsafe(32))
        config = json.dumps({"port": server.server_port, "session": token})
        with tempfile.NamedTemporaryFile(mode="w", dir=folder, delete=False) as tmp:
            tmp.write(config)
        os.replace(tmp.name, settings)
        print(
            "Open a game's Coaching tab in the simulator and select Use ChatGPT for this demo.",
            flush=True,
        )
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass
        finally:
            if settings.exists() and settings.read_text() == config:
                settings.unlink()


if __name__ == "__main__":
    main()
