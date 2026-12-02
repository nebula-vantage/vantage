#!/bin/bash
# Runs every test suite in the repository from one command:
#   scripts/test.sh
# Python suites run anywhere after `uv sync`. VantageKit's Swift tests need macOS with Xcode
# (Core ML, Vision, AVFoundation): they are skipped on other systems and fail the run on a
# Mac without Xcode, so a passing run on a Mac always includes the tracker parity tests.
# SwiftPM's scratch path lives outside the iCloud-synced ~/Documents tree, where codesigning
# the test bundle otherwise fails ("resource fork ... detritus").
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1  # repository root
status=0

run() {
    echo "== $1"
    shift
    "$@" || status=1
}

# --locked fails instead of silently rewriting uv.lock when pyproject.toml changed without it.
run "Python lint" uv run --locked ruff check .
run "Python formatting" uv run --locked ruff format --check .
run "Python types" uv run --locked mypy
# Each suite writes its own coverage data file; the coverage step combines them and fails below
# the floor in pyproject.toml ([tool.coverage.report] fail_under).
uv run --locked coverage erase
run "pipeline (python)" uv run --locked coverage run -m unittest discover -s pipeline/tests
run "ml (python)" uv run --locked coverage run -m unittest discover -s ml
run "tools/coreml (python)" uv run --locked coverage run -m unittest discover -s tools/coreml
run "Python coverage" bash -c "uv run --locked coverage combine --quiet && uv run --locked coverage report"
run "browser transport (JavaScript)" node --test pipeline/tests/web/*.test.cjs
run "rollout dashboard (JavaScript)" node --test dashboard/test/*.test.mjs
for script in pipeline/vantage/web/*.js site/*.js dashboard/public/*.js; do
    run "JavaScript syntax: $script" node --check "$script"
done
# The JavaScript tools are pinned in package-lock.json: run `npm ci` first (CI does).
run "JavaScript lint" npm run --silent lint
run "JavaScript types" npm run --silent typecheck

# Signing lives in ios/Config/Local.xcconfig. A team or bundle ID in the shared project file
# (e.g. from Xcode's Signing & Capabilities tab) would override everyone's local settings.
echo "== ios project: no hard-coded signing"
if grep -nE "DEVELOPMENT_TEAM|PRODUCT_BUNDLE_IDENTIFIER" ios/VantageMobile.xcodeproj/project.pbxproj; then
    echo "Move these settings to ios/Config/Local.xcconfig (see ios/README.md)." >&2
    status=1
fi

# shellcheck disable=SC2016 # The single-quoted bash -c script expands $HOME itself.
if [ "$(uname)" = "Darwin" ]; then
    # Prefer full Xcode over the Command Line Tools (no XCTest) unless DEVELOPER_DIR is set.
    if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app ]; then
        export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
    fi
    # SwiftLint with .swiftlint.yml when the version it pins is installed. Any other version stops
    # with an error, so it's skipped like a missing one; CI always installs the pinned version.
    lint_want="$(awk '/^swiftlint_version:/ {print $2}' .swiftlint.yml)"
    lint_have="$(swiftlint version 2>/dev/null || true)"
    if [ "$lint_have" = "$lint_want" ]; then
        run "Swift lint (SwiftLint $lint_have)" swiftlint lint --strict --quiet
    else
        echo "== Swift lint: skipped, needs SwiftLint $lint_want (found ${lint_have:-none}); CI runs it"
    fi
    # Everyone builds with the Xcode in .xcode-version (CI does too); different compilers
    # have disagreed on this code before.
    want="$(cat .xcode-version)"
    have="$(xcodebuild -version 2>/dev/null | awk 'NR==1 {print $2}' || true)"
    if [ "$have" != "$want" ]; then
        echo "warning: this repo uses Xcode $want (.xcode-version) but you have Xcode ${have:-none}." >&2
    fi
    if [ -z "$have" ]; then
        echo "error: Swift tests require full Xcode, including XCTest. Install Xcode $want and select it with DEVELOPER_DIR or xcode-select." >&2
        status=1
    else
        # Compiler warnings fail the build, as they do in CI's app build.
        run "ios/VantageKit (swift test)" bash -c \
            'cd ios/VantageKit && swift test --scratch-path "$HOME/Library/Caches/VantageKit-build" -Xswiftc -warnings-as-errors'
    fi
else
    echo "== ios/VantageKit (swift test): skipped, needs macOS with Xcode"
fi

exit "$status"
