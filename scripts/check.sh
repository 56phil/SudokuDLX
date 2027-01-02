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
  drift=$(git status --porcelain -- SudokuDLX.xcodeproj)
  if [ -n "$drift" ]; then
    printf '%s\n' "$drift" >&2
    echo "SudokuDLX.xcodeproj does not match project.yml; commit the regenerated project" >&2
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

echo "== swift test (with coverage) =="
swift test --enable-code-coverage

echo "== coverage gate =="
# The gate covers every file this suite is meant to exercise: the kit, the C++
# engine and the whole model layer under SudokuDLXUI. The SwiftUI layer
# (…View, …Banner, Appearance) reads 0% here because only the simulator suite
# drives it, so it is reported beside the verdict and `--ui` is its check.
if ! command -v jq >/dev/null 2>&1; then
  echo "jq is required for the coverage gate (brew install jq)" >&2
  exit 1
fi
min_coverage=${MIN_COVERAGE:-89}
gated_include='/Sources/(SudokuDLXKit|DLXCore)/|/Sources/SudokuDLXUI/'
gated_exclude='(View|Banner|Appearance)\.swift$'
codecov=$(swift test --show-codecov-path)
read -r covered total percent <<<"$(
  jq -r --arg inc "$gated_include" --arg exc "$gated_exclude" '
    def gated:
      ((.filename | test($inc)) and ((.filename | test($exc)) | not));
    [.data[0].files[] | select(gated)] as $files
    | ($files | map(.summary.lines.covered) | add) as $covered
    | ($files | map(.summary.lines.count) | add) as $total
    | "\($covered) \($total) \((($covered * 10000 / $total) | round) / 100)"
  ' "$codecov"
)"
echo "lowest covered in the gated scope:"
jq -r --arg inc "$gated_include" --arg exc "$gated_exclude" '
  def gated:
    ((.filename | test($inc)) and ((.filename | test($exc)) | not));
  .data[0].files[]
  | select(gated)
  | "  \(.summary.lines.percent | round)%\t\(.filename | sub(".*/Sources/"; "Sources/"))"
' "$codecov" | sort -n | head -5
views=$(jq -r --arg exc "$gated_exclude" '
  [.data[0].files[] | select(.filename | test($exc))]
  | (map(.summary.lines.covered) | add) as $c
  | (map(.summary.lines.count) | add) as $t
  | if $t > 0 then (($c * 10000 / $t) | round) / 100 else "n/a" end
' "$codecov")
if [ -z "$total" ] || [ "$total" -eq 0 ]; then
  echo "no files matched the gated scope ($gated_include minus $gated_exclude)" >&2
  exit 1
fi
printf 'covered %s/%s lines = %s%% (floor %s%%); SwiftUI views %s%% via --ui\n' \
  "$covered" "$total" "$percent" "$min_coverage" "$views"
if awk -v p="$percent" -v m="$min_coverage" 'BEGIN { exit !(p < m) }'; then
  echo "coverage fell to ${percent}%, below the ${min_coverage}% floor" >&2
  echo "raise it deliberately with MIN_COVERAGE=<n>, or cover the new code" >&2
  exit 1
fi

if [ "$ui" = 1 ]; then
  udid=$(scripts/ios-udid.sh)
  if [ -z "$udid" ]; then
    echo "no iPhone simulator available" >&2
    xcrun simctl list devices available >&2
    exit 1
  fi
  echo "== iOS UI tests (simulator $udid) =="
  xcodebuild -project SudokuDLX.xcodeproj \
    -scheme SudokuDLXiOS \
    -destination "platform=iOS Simulator,id=$udid" \
    -derivedDataPath .build/ios \
    CODE_SIGNING_ALLOWED=NO \
    test
fi

echo "== all checks passed =="
