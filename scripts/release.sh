#!/bin/bash
# Cuts a release: checks, tag, macOS bundle, GitHub release with the zip.
#
#   scripts/release.sh 0.4.1 path/to/notes.md
#
# The iOS bundle takes its version from project.yml, which main protection keeps
# from being edited in place — so bump MARKETING_VERSION in a pull request first
# and merge it, then run this on the merged main. The macOS bundle takes its
# version from the tag this script creates.
set -euo pipefail

usage() {
  echo "usage: scripts/release.sh <version> <notes-file>" >&2
  exit 2
}

[ $# -eq 2 ] || usage
version="$1"
notes="$2"

cd "$(dirname "$0")/.."

if ! [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "version must look like 1.2.3, got '$version'" >&2
  exit 1
fi
[ -f "$notes" ] || { echo "notes file not found: $notes" >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "working tree is not clean" >&2; exit 1; }

git fetch --quiet --tags origin
branch=$(git rev-parse --abbrev-ref HEAD)
[ "$branch" = main ] || { echo "release from main, not '$branch'" >&2; exit 1; }
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] ||
  { echo "main is not pushed; push it first" >&2; exit 1; }

declared=$(sed -n 's/.*MARKETING_VERSION: *"\{0,1\}\([0-9.]*\)"\{0,1\}.*/\1/p' project.yml | head -1)
if [ "$declared" != "$version" ]; then
  cat >&2 <<MESSAGE
project.yml declares MARKETING_VERSION $declared, but this release is $version.
Open a pull request bumping it to $version, merge it, then run this again:
  scripts/release.sh $version $notes
MESSAGE
  exit 1
fi

if git rev-parse "v$version" >/dev/null 2>&1; then
  echo "tag v$version already exists" >&2
  exit 1
fi

echo "== checks =="
scripts/check.sh --ui

echo "== tag and push =="
git tag -a "v$version" -m "Release $version"
SKIP_CHECKS=1 git push origin "v$version"

echo "== macOS bundle =="
./build-app.sh >/dev/null
built=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" dist/SudokuDLX.app/Contents/Info.plist)
if [ "$built" != "$version" ]; then
  echo "bundle reports $built, expected $version" >&2
  exit 1
fi
echo "bundle reports $built"

echo "== zip and release =="
ditto -c -k --keepParent dist/SudokuDLX.app "dist/SudokuDLX-$version.zip"
gh release create "v$version" \
  --title "$version" \
  --notes-file "$notes" \
  "dist/SudokuDLX-$version.zip"

echo "== released v$version =="
