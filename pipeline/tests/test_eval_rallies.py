import importlib.util
import json
import tempfile
import unittest
from pathlib import Path
from typing import Any

_PATH = Path(__file__).parents[1] / "diagnostics" / "eval_rallies.py"
_SPEC = importlib.util.spec_from_file_location("eval_rallies", _PATH)
assert _SPEC is not None and _SPEC.loader is not None
eval_rallies = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(eval_rallies)


class ScoreTest(unittest.TestCase):
    def test_perfect_prediction(self):
        labels = [(1.0, 20.0), (30.0, 38.0)]
        report = eval_rallies.score(labels, labels, 60.0, 0.9)
        self.assertEqual(report["rallies_found"], 2)
        self.assertEqual(report["rallies_kept"], 2)
        self.assertAlmostEqual(report["play_lost_s"], 0.0)
        self.assertAlmostEqual(report["downtime_kept_s"], 0.0)
        self.assertEqual(report["predicted_without_label"], 0)

    def test_no_prediction_loses_all_play(self):
        report = eval_rallies.score([], [(1.0, 20.0)], 60.0, 0.9)
        self.assertEqual(report["rallies_found"], 0)
        self.assertAlmostEqual(report["play_lost_s"], 19.0)
        self.assertAlmostEqual(report["downtime_s"], 41.0)
        self.assertAlmostEqual(report["downtime_kept_s"], 0.0)

    def test_partial_split_and_spurious_rallies(self):
        labels = [(10.0, 20.0)]
        # The label is split in two with a 2 s hole; one prediction runs 1 s past its end,
        # and one falls in downtime.
        predicted = [(10.0, 14.0), (16.0, 21.0), (40.0, 45.0)]
        report = eval_rallies.score(predicted, labels, 60.0, 0.9)
        rally = report["per_rally"][0]
        self.assertAlmostEqual(rally["kept_fraction"], 0.8)
        self.assertEqual(rally["predicted_rallies"], 2)
        self.assertEqual(report["rallies_found"], 1)
        self.assertEqual(report["rallies_kept"], 0)
        self.assertAlmostEqual(report["play_lost_s"], 2.0)
        self.assertAlmostEqual(report["downtime_kept_s"], 6.0)
        self.assertEqual(report["predicted_without_label"], 1)
        self.assertEqual(eval_rallies.score(predicted, labels, 60.0, 0.8)["rallies_kept"], 1)

    def test_touching_intervals_do_not_overlap(self):
        self.assertEqual(eval_rallies.overlap((0.0, 5.0), (5.0, 9.0)), 0.0)


class RunTrackingTest(unittest.TestCase):
    def test_takes_tracking_from_the_run_and_analysis_from_config(self):
        config: dict[str, Any] = {
            "detection": {"device": "cpu"},
            "model": {"path": "yolo26n.pt"},
            "stats": {"rally_gap_s": 3.0},
        }
        tracking: dict[str, Any] = {"detection": {"device": "mps"}, "model_sha256": "abc"}
        merged = eval_rallies.with_run_tracking(config, tracking)
        self.assertEqual(merged["detection"], {"device": "mps"})
        self.assertEqual(merged["model"], {"path": "yolo26n.pt"})
        self.assertEqual(merged["stats"], {"rally_gap_s": 3.0})
        self.assertNotIn("model_sha256", merged)
        merged["detection"]["device"] = "0"
        self.assertEqual(tracking["detection"]["device"], "mps")
        self.assertEqual(config["detection"]["device"], "cpu")


class OnsetReportTest(unittest.TestCase):
    def test_rates_in_play_and_downtime(self):
        labels = [(10.0, 20.0), (30.0, 40.0)]
        onsets = [11.0, 12.0, 15.0, 20.0, 25.0, 31.0]
        report = eval_rallies.onset_report(onsets, labels, 60.0)
        self.assertEqual(report["onsets"], 6)
        self.assertEqual(report["per_rally"], [4, 1])
        self.assertAlmostEqual(report["play_rate_s"], 5 / 20)
        self.assertAlmostEqual(report["downtime_rate_s"], 1 / 40)

    def test_no_labels_or_no_downtime_has_zero_rates(self):
        self.assertEqual(eval_rallies.onset_report([1.0], [], 10.0)["play_rate_s"], 0.0)
        self.assertEqual(
            eval_rallies.onset_report([1.0], [(0.0, 10.0)], 10.0)["downtime_rate_s"], 0.0
        )


class LoadLabelsTest(unittest.TestCase):
    def write(self, rallies):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        path = Path(directory.name) / "clip.json"
        path.write_text(json.dumps({"video": "clip.mov", "rallies": rallies}))
        return path

    def test_reads_ordered_rallies(self):
        path = self.write([[1, 20], [30, 57.524]])
        self.assertEqual(eval_rallies.load_labels(path, 57.5), [(1.0, 20.0), (30.0, 57.524)])

    def test_rejects_invalid_rallies(self):
        for rallies in ([[5, 3]], [[1, 10], [9, 12]], [[1, 70]], [[-1, 3]]):
            with self.subTest(rallies=rallies), self.assertRaises(ValueError):
                eval_rallies.load_labels(self.write(rallies), 60.0)

    def test_committed_labels_are_valid(self):
        labels = Path(__file__).parents[2] / "ml" / "labels" / "rallies"
        for path in sorted(labels.glob("*.json")):
            with self.subTest(path=path.name):
                self.assertTrue(eval_rallies.load_labels(path, float("inf")))


if __name__ == "__main__":
    unittest.main()
