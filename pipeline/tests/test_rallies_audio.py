import tempfile
import unittest
import wave
from pathlib import Path

import cv2
import numpy as np
from helpers import AUDIO_RATE, add_pop, noise, settings
from vantage.rallies.audio import hit_onsets, read_audio, video_hit_onsets


def write_wav(path, samples, rate=AUDIO_RATE):
    with wave.open(str(path), "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(rate)
        out.writeframes((np.clip(samples, -1, 1) * 32767).astype(np.int16).tobytes())


class HitOnsetsTest(unittest.TestCase):
    def setUp(self):
        self.cfg = settings()

    def test_pops_are_found_at_their_times(self):
        signal = noise(5)
        times = [0.5, 1.4, 2.25, 4.0]
        for t in times:
            add_pop(signal, t)
        onsets = hit_onsets(signal, AUDIO_RATE, self.cfg)
        self.assertEqual(len(onsets), len(times))
        for found, expected in zip(onsets, times, strict=True):
            self.assertAlmostEqual(found, expected, delta=0.01)

    def test_steady_noise_and_slow_swell_are_not_hits(self):
        signal = noise(5) * np.linspace(0.2, 5, 5 * AUDIO_RATE).astype(np.float32)
        self.assertEqual(hit_onsets(signal, AUDIO_RATE, self.cfg), [])

    def test_echo_counts_once(self):
        signal = noise(2)
        add_pop(signal, 1.0)
        add_pop(signal, 1.08, amplitude=0.4)
        self.assertEqual(len(hit_onsets(signal, AUDIO_RATE, self.cfg)), 1)

    def test_too_short_is_empty(self):
        self.assertEqual(hit_onsets(np.zeros(10, np.float32), AUDIO_RATE, self.cfg), [])


class ReadAudioTest(unittest.TestCase):
    def setUp(self):
        self.cfg = settings()
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.dir = Path(directory.name)

    def test_decodes_resamples_and_finds_hits(self):
        # Recorded at 48 kHz, as phones do; read_audio resamples to the configured rate.
        rate = 48000
        signal = noise(3, rate=rate)
        for t in (0.6, 1.9):
            add_pop(signal, t, rate=rate)
        path = self.dir / "clip.wav"
        write_wav(path, signal, rate)

        samples = read_audio(path, AUDIO_RATE)
        assert samples is not None
        self.assertEqual(samples.dtype, np.float32)
        self.assertAlmostEqual(len(samples) / AUDIO_RATE, 3.0, delta=0.05)
        onsets = video_hit_onsets(path, self.cfg)
        assert onsets is not None
        self.assertEqual(len(onsets), 2)
        for found, expected in zip(onsets, (0.6, 1.9), strict=True):
            self.assertAlmostEqual(found, expected, delta=0.02)

    def test_video_without_audio_is_none(self):
        path = self.dir / "silent.mp4"
        writer = cv2.VideoWriter(str(path), cv2.VideoWriter.fourcc(*"mp4v"), 6, (64, 48))
        for _ in range(6):
            writer.write(np.zeros((48, 64, 3), np.uint8))
        writer.release()
        self.assertIsNone(read_audio(path, AUDIO_RATE))
        self.assertIsNone(video_hit_onsets(path, self.cfg))

    def test_unreadable_file_raises(self):
        with self.assertRaisesRegex(RuntimeError, "Could not decode audio"):
            read_audio(self.dir / "missing.mp4", AUDIO_RATE)


if __name__ == "__main__":
    unittest.main()
