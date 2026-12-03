# Fuzzing

Coverage-guided fuzz targets for the desktop app's Python code, written with
[Atheris](https://github.com/google/atheris) and run by
[ClusterFuzzLite](https://google.github.io/clusterfuzzlite/):

| Target | What must hold for any input |
| --- | --- |
| `game_names_fuzzer.py` | Every video file name gets a game name of at most 120 characters, and that name reads back unchanged (the games list reads saved names again). |
| `coaching_fuzzer.py` | Statistics sent for a coaching report are refused with a `ValueError`, or become a report and offline answers without any other exception. |
| `coach_answers_fuzzer.py` | Whatever an AI coach engine answers is cleaned to this game's moment ids and times inside the video, or refused with `EngineError`, without any other exception. |

The [Fuzz workflow](../.github/workflows/fuzz.yml) builds them in OSS-Fuzz's Python image
([.clusterfuzzlite/](../.clusterfuzzlite)) and runs them for five minutes on each pull
request that changes `pipeline/vantage/`, `fuzz/` or the fuzzing setup, and for 30 minutes
every week. A crash fails the run. The input that caused it is in the run's
`current-testcase` artifact, and the log shows the exception and its traceback.

## Running a target yourself

Atheris needs Linux, or a Clang with libFuzzer (Homebrew's `llvm` on a Mac). On Linux:

```bash
pip install atheris
python3 fuzz/seed_corpora.py /tmp/seeds && unzip -o -d /tmp/corpus /tmp/seeds/game_names_fuzzer_seed_corpus.zip
PYTHONPATH=pipeline python3 fuzz/game_names_fuzzer.py /tmp/corpus -max_total_time=60
```

Pass a crash's input file instead of the corpus folder to reproduce it. To build exactly
what CI runs, use OSS-Fuzz's helper on a checkout of
[google/oss-fuzz](https://github.com/google/oss-fuzz):
`python infra/helper.py build_fuzzers --external /path/to/vantage` (needs Docker).

## Adding a target

Add `fuzz/<name>_fuzzer.py` with a `test_one_input(data: bytes)` function that raises on
behavior that is wrong for any input, and seeds for it in `seed_corpora.py`. Import the
`vantage` modules under `atheris.instrument_imports(include=["vantage"])`, and NumPy before
it (see `coach_answers_fuzzer.py`). `build.sh`
builds every `*_fuzzer.py`. Keep targets to modules that import without PyTorch or OpenCV,
which the fuzzing image doesn't install; add anything else they need to
`requirements.txt`, pinned with its wheel's hash.
