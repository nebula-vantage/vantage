# The image ClusterFuzzLite builds the fuzz targets in: OSS-Fuzz's Python builder, with Atheris.
# Pinned by digest; Dependabot proposes updates (.github/dependabot.yml).
FROM gcr.io/oss-fuzz-base/base-builder-python@sha256:3644bf12da09a918fcbb3aacfc55e137300169cac657a1e33be3008fa4787ccc
COPY . $SRC/vantage
WORKDIR $SRC/vantage
COPY .clusterfuzzlite/build.sh $SRC/
