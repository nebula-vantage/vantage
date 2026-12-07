"""The web app and the iPhone app are one product: same palette, same account words.

See docs/app-experience.md. These checks fail when one side changes without the other.
"""

import re
import unittest
from pathlib import Path

from vantage import accounts

ROOT = Path(__file__).resolve().parents[2]
WEB = ROOT / "pipeline" / "vantage" / "web"
IOS = ROOT / "ios"
THEME = IOS / "VantageMobile" / "DesignSystem" / "Theme.swift"
# app.css custom property -> Theme.Colors member.
COLOURS = {
    "bg": "background",
    "surface": "surface",
    "ink": "ink",
    "muted": "inkSecondary",
    "faint": "inkTertiary",
    "line": "hairline",
    "track": "track",
    "accent": "accent",
    "accent-surface": "accentSurface",
    "accent-ink": "accentInk",
    "positive": "positive",
    "error": "error",
    "error-surface": "errorSurface",
    "error-line": "errorLine",
    "ink-on-dark": "inkOnDark",
    "video": "videoBackground",
    "court-surround": "courtSurround",
    "court-surface": "courtSurface",
    "court-line": "courtLine",
}
ACCOUNT_MESSAGES = (
    accounts.NAME_ERROR,
    accounts.EMAIL_ERROR,
    accounts.PASSWORD_ERROR,
    accounts.SIGN_IN_ERROR,
    accounts.LOCKED_ERROR,
    accounts.CURRENT_PASSWORD_ERROR,
)
SCREEN_COPY = (
    "Sign in to Vantage",
    "Forgot password?",
    "Where your games live",
    "Bring your game into focus.",
    "Your next game starts here.",
    # The game screen's stats (docs/app-experience.md, Game screen).
    "Projected speed",
    "Court-plane estimate",
    "Landing spots",
    "Close calls",
    "About these estimates",
    # Coaching (docs/app-experience.md, Coaching).
    "Session insights",
    "Review moments",
    "Practice plan",
    "How to practice",
    "Ask your coach",
)

# iOS reports clip coverage and detected events separately. The web keeps its own labels.
PLATFORM_STATS_COPY = {
    "web": ("Estimated rallies", "Net crossings", "Ball observed"),
    "ios": (
        "Clip stats",
        "Frames analyzed",
        "Ball tracked",
        "Rallies detected",
        "Net crossings detected",
    ),
}


def _code(text, comment):
    """Source without whole-line comments or anything from the first #Preview on, so copy that
    only survives in a comment, a preview or a test can't satisfy these checks."""
    text = text.split("#Preview", 1)[0]
    return "\n".join(line for line in text.splitlines() if not line.lstrip().startswith(comment))


def swift_sources():
    """The shipped iPhone code: the app and VantageKit's library sources, not its tests."""
    paths = sorted((IOS / "VantageMobile").rglob("*.swift"))
    paths += sorted((IOS / "VantageKit" / "Sources").rglob("*.swift"))
    return "\n".join(_code(path.read_text(), "//") for path in paths)


def web_sources():
    return (WEB / "index.html").read_text() + _code((WEB / "app.js").read_text(), "//")


def literal(text):
    """A string as it appears quoted in code or between HTML tags."""
    return (f'"{text}"', f"`{text}`", f">{text}<", f">{text}\n")


def first_group(pattern: str, text: str, flags: int = 0) -> str:
    """The first capture group of a pattern the source must contain."""
    match = re.search(pattern, text, flags)
    assert match is not None, f"no match for {pattern!r}"
    return match.group(1)


class DesignParityTests(unittest.TestCase):
    def test_web_and_iphone_colours_match_in_light_and_dark(self):
        css_text, theme = (WEB / "app.css").read_text(), THEME.read_text()
        hexes = r"--([\w-]+):\s*#([0-9a-fA-F]{6})\b"
        light = dict(re.findall(hexes, first_group(r":root\s*\{(.*?)\}", css_text, re.DOTALL)))
        # :root.dark overrides what changes; the accent, video and brand panel stay.
        dark = light | dict(
            re.findall(hexes, first_group(r":root\.dark\s*\{(.*?)\}", css_text, re.DOTALL))
        )
        fixed = r"static let (\w+) = Color\(hex: 0x([0-9A-Fa-f]{6})\)"
        themed = r"static let (\w+) = Color\(light: 0x([0-9A-Fa-f]{6}), dark: 0x([0-9A-Fa-f]{6})\)"
        swift = {name: (value, value) for name, value in re.findall(fixed, theme)}
        swift |= {name: (lit, drk) for name, lit, drk in re.findall(themed, theme)}
        for web, ios in COLOURS.items():
            with self.subTest(web=web, ios=ios):
                self.assertEqual(light[web].lower(), swift[ios][0].lower(), "light")
                self.assertEqual(dark[web].lower(), swift[ios][1].lower(), "dark")

    def test_sample_game_is_the_same_in_both_apps(self):
        # The iPhone bundles a copy of the web's synthetic sample game.
        self.assertEqual(
            (IOS / "VantageMobile" / "Resources" / "sample-game-stats.json").read_bytes(),
            (WEB / "demo-stats.json").read_bytes(),
        )

    def test_card_radius_matches(self):
        css = first_group(r"--radius:\s*(\d+)px", (WEB / "app.css").read_text())
        swift = first_group(r"static let card: CGFloat = (\d+)", THEME.read_text())
        self.assertEqual(css, swift)

    def assertShipped(self, text, source, where):
        self.assertTrue(
            any(form in source for form in literal(text)), f"{where} doesn't ship {text!r}"
        )

    def test_account_messages_are_shared_word_for_word(self):
        web, ios = web_sources(), swift_sources()
        for message in ACCOUNT_MESSAGES:
            with self.subTest(message=message):
                # The browser checks name, email and password itself before asking the server.
                if message in (accounts.NAME_ERROR, accounts.EMAIL_ERROR, accounts.PASSWORD_ERROR):
                    self.assertShipped(message, web, "the web app")
                self.assertShipped(message, ios, "the iPhone app")

    def test_screens_use_the_same_copy(self):
        web, ios = web_sources(), swift_sources()
        for text in SCREEN_COPY:
            with self.subTest(text=text):
                self.assertShipped(text, web, "the web app")
                self.assertShipped(text, ios, "the iPhone app")

    def test_optional_local_account_copy(self):
        self.assertShipped("Create your account", web_sources(), "the web app")
        self.assertShipped("Create a local account", swift_sources(), "the iPhone app")

    def test_platform_stats_copy(self):
        for platform, source in (("web", web_sources()), ("ios", swift_sources())):
            for text in PLATFORM_STATS_COPY[platform]:
                with self.subTest(platform=platform, text=text):
                    self.assertShipped(text, source, platform)


if __name__ == "__main__":
    unittest.main()
