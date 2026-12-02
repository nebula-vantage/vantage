"""Draw brand title overlays (transparent PNG) and the end card for the explainer."""

import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

SP = Path(sys.argv[1])
OUT = SP / "explainer" / "ov"
OUT.mkdir(parents=True, exist_ok=True)
F = SP / "fonts"
W, H = 1920, 1080
INK = (23, 35, 29)
PAPER = (247, 247, 242)
ORANGE = (232, 89, 12)
MUTED = (98, 104, 95)


def disp(size):
    return ImageFont.truetype(str(F / "bricolage-800.ttf"), size)


def mono(size):
    return ImageFont.truetype(str(F / "plexmono.ttf"), size)


def sans(size):
    return ImageFont.truetype(str(F / "plexsans.ttf"), size)


SCENES = [
    ("", "Why did you lose that point?"),
    ("01 · FILM", "One phone. Behind the baseline."),
    ("02 · TRACK", "Players and ball, tracked on your device."),
    ("03 · REPLAY", "Any rally, from any angle."),
    ("04 · PRACTICE", "A plan built from your own game."),
]


def scrim():
    """Dark gradient along the bottom so white type reads over any footage."""
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    px = img.load()
    if px is None:  # Pillow returns None only for an image without pixel data
        raise RuntimeError("new RGBA image has no pixel access")
    top = int(H * 0.52)
    for y in range(top, H):
        a = int(175 * ((y - top) / (H - top)) ** 1.4)
        for x in range(W):
            px[x, y] = (*INK, a)
    return img


def scene_overlay(i, eyebrow, line):
    img = scrim()
    text_layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(text_layer)
    x, y = 110, H - 120
    font = disp(76)
    d.text((x, y), line, font=font, fill=PAPER, anchor="ls")
    if eyebrow:
        d.ellipse((x, y - 128, x + 12, y - 116), fill=ORANGE)
        d.text((x + 26, y - 112), eyebrow, font=mono(28), fill=PAPER, anchor="ls")
    # small wordmark top-right
    wm = disp(40)
    wx = W - 110
    d.text((wx, 100), ".", font=wm, fill=ORANGE, anchor="rs")
    dot_w = d.textlength(".", font=wm)
    d.text((wx - dot_w, 100), "vantage", font=wm, fill=PAPER, anchor="rs")
    # soft ink shadow from the text's own alpha, so type reads on light footage too
    alpha = text_layer.split()[3]
    shadow = Image.new("RGBA", (W, H), (*INK, 0))
    shadow.putalpha(alpha.point(lambda a: int(a * 0.75)).filter(ImageFilter.GaussianBlur(10)))
    img = Image.alpha_composite(Image.alpha_composite(img, shadow), text_layer)
    img.save(OUT / f"s{i}.png")


def end_card():
    img = Image.new("RGB", (W, H), PAPER)
    d = ImageDraw.Draw(img)
    big = disp(200)
    word = "vantage"
    ww = d.textlength(word, font=big)
    dw = d.textlength(".", font=big)
    x0 = (W - ww - dw) / 2
    d.text((x0, 520), word, font=big, fill=INK, anchor="ls")
    d.text((x0 + ww, 520), ".", font=big, fill=ORANGE, anchor="ls")
    d.text(
        (W / 2, 615),
        "Pickleball film review for iPhone and Mac.",
        font=sans(46),
        fill=INK,
        anchor="ms",
    )
    # button
    label = "Get early access"
    bf = disp(44)
    bw = d.textlength(label, font=bf) + 110
    bx, by = (W - bw) / 2, 690
    d.rounded_rectangle((bx, by, bx + bw, by + 96), radius=14, fill=INK)
    d.text((W / 2, by + 63), label, font=bf, fill=PAPER, anchor="ms")
    d.text(
        (W / 2, 900),
        "3D REPLAY AND AI COACHING ON MAC TODAY · TRACKING ON IPHONE AND MAC",
        font=mono(24),
        fill=MUTED,
        anchor="ms",
    )
    img.save(OUT / "end.png")


for i, (eyebrow, line) in enumerate(SCENES, 1):
    scene_overlay(i, eyebrow, line)
end_card()
print(sorted(p.name for p in OUT.iterdir()))
