"""Assemble the explainer: 5 scene clips + title overlays + per-scene VO + end card + music bed."""

import json
import subprocess
import sys
from pathlib import Path

SP = Path(sys.argv[1])
OUT = Path(sys.argv[2])
E = SP / "explainer"
SEG = E / "seg"
SEG.mkdir(exist_ok=True)
FPS = 24
LEAD = 0.35  # seconds of picture before each line starts
TAIL = 0.55  # breathing room after each line


def dur(p):
    r = subprocess.run(
        ["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "json", str(p)],
        capture_output=True,
        text=True,
        check=True,
    )
    return float(json.loads(r.stdout)["format"]["duration"])


def run(args):
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", *args], check=True)


segs = []
for i in range(1, 6):
    clip, vo, ov = E / f"c{i}.mp4", SP / "vo" / f"l{i}.mp3", E / "ov" / f"s{i}.png"
    cd, vd = dur(clip), dur(vo)
    d = max(cd, LEAD + vd + TAIL)
    stretch = d / cd
    out = SEG / f"seg{i}.mp4"
    run(
        [
            "-i",
            str(clip),
            "-loop",
            "1",
            "-i",
            str(ov),
            "-i",
            str(vo),
            "-filter_complex",
            (
                f"[0:v]setpts={stretch:.4f}*PTS,scale=1920:1080:flags=lanczos,fps={FPS},format=yuv420p[v];"
                f"[1:v]format=rgba,fade=in:st=0.25:d=0.4:alpha=1[o];"
                f"[v][o]overlay=shortest=1,trim=duration={d:.3f}[vo];"
                f"[2:a]adelay={int(LEAD * 1000)}|{int(LEAD * 1000)},apad,atrim=duration={d:.3f},"
                f"aformat=sample_rates=48000:channel_layouts=stereo[a]"
            ),
            "-map",
            "[vo]",
            "-map",
            "[a]",
            "-t",
            f"{d:.3f}",
            "-c:v",
            "libx264",
            "-preset",
            "medium",
            "-crf",
            "18",
            "-c:a",
            "aac",
            "-b:a",
            "192k",
            str(out),
        ]
    )
    segs.append((out, d))
    print(f"scene {i}: clip {cd:.2f}s, line {vd:.2f}s -> {d:.2f}s (x{stretch:.2f})")

# end card: line 6 over the paper card, fade in from the last scene
vo6 = SP / "vo" / "l6.mp3"
d = max(4.0, 0.5 + dur(vo6) + 0.9)
end = SEG / "seg6.mp4"
run(
    [
        "-loop",
        "1",
        "-framerate",
        str(FPS),
        "-i",
        str(E / "ov" / "end.png"),
        "-i",
        str(vo6),
        "-filter_complex",
        (
            f"[0:v]format=yuv420p,fade=in:st=0:d=0.35,trim=duration={d:.3f}[v];"
            f"[1:a]adelay=500|500,apad,atrim=duration={d:.3f},aformat=sample_rates=48000:channel_layouts=stereo[a]"
        ),
        "-map",
        "[v]",
        "-map",
        "[a]",
        "-t",
        f"{d:.3f}",
        "-c:v",
        "libx264",
        "-preset",
        "medium",
        "-crf",
        "18",
        "-c:a",
        "aac",
        "-b:a",
        "192k",
        str(end),
    ]
)
segs.append((end, d))
total = sum(s[1] for s in segs)

lst = SEG / "list.txt"
lst.write_text("".join(f"file '{s[0]}'\n" for s in segs))
joined = SEG / "joined.mp4"
run(["-f", "concat", "-safe", "0", "-i", str(lst), "-c", "copy", str(joined)])

# music bed under the VO: ducked, faded out at the end, then loudness-normalised for social
run(
    [
        "-i",
        str(joined),
        "-i",
        str(E / "music.mp3"),
        "-filter_complex",
        (
            f"[1:a]atrim=duration={total:.3f},volume=0.16,afade=out:st={total - 1.6:.3f}:d=1.6,"
            f"aformat=sample_rates=48000:channel_layouts=stereo[m];"
            f"[0:a][m]amix=inputs=2:duration=first:normalize=0,loudnorm=I=-14:TP=-1.5:LRA=11[a]"
        ),
        "-map",
        "0:v",
        "-map",
        "[a]",
        "-c:v",
        "libx264",
        "-preset",
        "slow",
        "-crf",
        "23",
        "-pix_fmt",
        "yuv420p",
        "-c:a",
        "aac",
        "-b:a",
        "160k",
        "-movflags",
        "+faststart",
        str(OUT),
    ]
)
print(f"wrote {OUT} ({total:.2f}s)")
