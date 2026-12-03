# The image ClusterFuzzLite builds the fuzz targets in: OSS-Fuzz's Python builder, with Atheris.
# Pinned by digest; Dependabot proposes updates (.github/dependabot.yml).
FROM gcr.io/oss-fuzz-base/base-builder-python@sha256:29c5f0e277a3f17bb6f401c046a8f0e232d1fbf87a87e27481d6374c3b242671
COPY . $SRC/vantage
WORKDIR $SRC/vantage
COPY .clusterfuzzlite/build.sh $SRC/
