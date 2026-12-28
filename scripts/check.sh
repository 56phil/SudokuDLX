#!/bin/bash
# One definition of "green": the formatter lint, the generated Xcode project,
# the package build and its tests, plus — with --ui — the iOS UI suite in a
# simulator. CI runs this script, so a local run and the gate cannot drift apart.
set -euo pipefail

cd "$(dirname "$0")/.."

ui=0
for argument in "$@"; do
  case "$argument" in
    --ui) ui=1 ;;
    --no-ui) ui=0 ;;
    *)
      echo "usage: scripts/check.sh [--ui]" >&2
      exit 2
      ;;
  esac
done

echo "== swift-format lint =="
# Xcode ships swift-format in the toolchain without putting it on PATH.
formatter=$(command -v swift-format || xcrun --find swift-format 2>/dev/null || true)
if [ -z "$formatter" ]; then
  echo "swift-format not found; select an Xcode 16 or newer toolchain" >&2
  exit 1
fi
# The linter reports warnings and still exits 0, so treat any output as failure.
if ! lint=$("$formatter" lint --recursive Sources Tests 2>&1) || [ -n "$lint" ]; then
  printf '%s\n' "$lint" >&2
  echo "run: swift-format format --in-place --recursive Sources Tests" >&2
  exit 1
fi

echo "== xcodegen generate (project drift) =="
if command -v xcodegen >/dev/null 2>&1; then
  xcodegen generate
  drift=$(git status --porcelain -- SudokuDLXiOS.xcodeproj)
  if [ -n "$drift" ]; then
    printf '%s\n' "$drift" >&2
    echo "SudokuDLXiOS.xcodeproj does not match project.yml; commit the regenerated project" >&2
    exit 1
  fi
elif [ "${REQUIRE_XCODEGEN:-0}" = 1 ]; then
  echo "xcodegen is required here (REQUIRE_XCODEGEN=1) but not installed" >&2
  exit 1
else
  echo "xcodegen not installed; skipping the generated-project drift check" >&2
fi

echo "== swift build (release) =="
swift build -c release

echo "== swift test =="
swift test

if [ "$ui" = 1 ]; then
  udid=$(scripts/ios-udid.sh)
  if [ -z "$udid" ]; then
    echo "no iPhone simulator available" >&2
    xcrun simctl list devices available >&2
    exit 1
  fi
  echo "== iOS UI tests (simulator $udid) =="
  xcodebuild -project SudokuDLXiOS.xcodeproj \
    -scheme SudokuDLXiOS \
    -destination "platform=iOS Simulator,id=$udid" \
    -derivedDataPath .build/ios \
    CODE_SIGNING_ALLOWED=NO \
    test
fi

echo "== all checks passed =="
