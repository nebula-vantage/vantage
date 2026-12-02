#!/bin/bash -eu
# Builds each fuzz/*_fuzzer.py into a standalone fuzzer in $OUT, with seed corpora. The targets
# only import pure-Python modules of the vantage package, so they're bundled from the source
# tree instead of installing the package and its dependencies (PyTorch, OpenCV).
export PYTHONPATH="$SRC/vantage/pipeline"
for fuzzer in fuzz/*_fuzzer.py; do
  compile_python_fuzzer "$fuzzer"
done
python3 fuzz/seed_corpora.py "$OUT"
