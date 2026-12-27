#!/bin/bash
# One definition of "green": the package build and its tests, plus — with --ui —
# the iOS UI suite in a simulator. CI runs this script, so a local run and the
# gate cannot drift apart.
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
