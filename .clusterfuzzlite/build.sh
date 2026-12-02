#!/bin/bash -eu
# Builds each fuzz/*_fuzzer.py into a standalone fuzzer in $OUT, with seed corpora. The targets
# import modules of the vantage package that need only NumPy, so they're bundled from the source
# tree instead of installing the package and its dependencies (PyTorch, OpenCV).
pip3 install --require-hashes --only-binary :all: -r fuzz/requirements.txt
export PYTHONPATH="$SRC/vantage/pipeline"
for fuzzer in fuzz/*_fuzzer.py; do
  extra=()
  if grep -q "^import numpy" "$fuzzer"; then
    # NumPy's C extensions import this module themselves, where PyInstaller can't see it.
    extra=(--hidden-import numpy._core._exceptions)
  fi
  compile_python_fuzzer "$fuzzer" "${extra[@]}"
done
python3 fuzz/seed_corpora.py "$OUT"
