#!/bin/bash
# Points this clone's hooks at scripts/hooks so the pre-push checks travel with
# the repository instead of living in someone's .git directory.
set -euo pipefail

cd "$(dirname "$0")/.."

git config core.hooksPath scripts/hooks
chmod +x scripts/hooks/pre-push scripts/check.sh scripts/ios-udid.sh scripts/release.sh

cat <<'DONE'
Hooks installed: core.hooksPath = scripts/hooks

Every push now runs scripts/check.sh (swift build + swift test).
  CHECK_UI=1 git push   also run the iOS UI suite
  SKIP_CHECKS=1 git push   push without checks, once
DONE
