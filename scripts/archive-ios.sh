#!/bin/bash
# Archives the iOS app, exports an App Store .ipa, and optionally uploads it.
#
# Signing cannot live in the repository, so archiving needs an Apple Developer
# team in the keychain and its identifier in TEAM_ID:
#
#   TEAM_ID=ABCDE12345 scripts/archive-ios.sh
#   TEAM_ID=ABCDE12345 scripts/archive-ios.sh --upload
#
# --upload also needs an App Store Connect API key:
#   APP_STORE_API_KEY_PATH  path to AuthKey_<id>.p8
#   APP_STORE_API_KEY_ID    the key's identifier
#   APP_STORE_API_ISSUER    the issuer identifier
#
# Without --upload the .ipa can be delivered with Transporter.
set -euo pipefail

cd "$(dirname "$0")/.."

upload=0
if [ $# -gt 1 ]; then
  echo "usage: scripts/archive-ios.sh [--upload]" >&2
  exit 2
fi
case "${1:-}" in
  "") ;;
  --upload) upload=1 ;;
  *)
    echo "usage: scripts/archive-ios.sh [--upload]" >&2
    exit 2
    ;;
esac

: "${TEAM_ID:?set TEAM_ID to your Apple Developer team identifier}"

version=$(sed -n 's/.*MARKETING_VERSION: *"\{0,1\}\([0-9.]*\)"\{0,1\}.*/\1/p' project.yml | head -1)
[ -n "$version" ] || { echo "no MARKETING_VERSION in project.yml" >&2; exit 1; }

# App Store Connect rejects a build number it has already accepted, so default
# to the commit count (monotonic on main) and let BUILD_NUMBER override it.
build_number="${BUILD_NUMBER:-$(git rev-list --count HEAD)}"

archive="dist/SudokuDLX-iOS.xcarchive"
export_dir="dist/ios"
rm -rf "$archive" "$export_dir"
mkdir -p "$export_dir"

echo "== archive $version ($build_number) =="
xcodebuild -project SudokuDLX.xcodeproj -scheme SudokuDLXiOS \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$archive" \
  CURRENT_PROJECT_VERSION="$build_number" \
  DEVELOPMENT_TEAM="$TEAM_ID" -allowProvisioningUpdates archive

cat > "$export_dir/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key>
	<string>app-store-connect</string>
	<key>teamID</key>
	<string>${TEAM_ID}</string>
	<key>uploadSymbols</key>
	<true/>
</dict>
</plist>
PLIST

echo "== export =="
xcodebuild -exportArchive -archivePath "$archive" -exportPath "$export_dir" \
  -exportOptionsPlist "$export_dir/ExportOptions.plist" -allowProvisioningUpdates

ipa=$(find "$export_dir" -maxdepth 1 -name '*.ipa' -print -quit)
[ -n "$ipa" ] || { echo "no .ipa was exported" >&2; exit 1; }
echo "ipa: $ipa"

if [ "$upload" = 1 ]; then
  : "${APP_STORE_API_KEY_PATH:?set APP_STORE_API_KEY_PATH}"
  : "${APP_STORE_API_KEY_ID:?set APP_STORE_API_KEY_ID}"
  : "${APP_STORE_API_ISSUER:?set APP_STORE_API_ISSUER}"

  # altool looks for the key in ./private_keys, so keep the copy in a temporary
  # directory: the repository never holds a credential.
  key_dir=$(mktemp -d)
  trap 'rm -rf "$key_dir"' EXIT
  mkdir -p "$key_dir/private_keys"
  cp "$APP_STORE_API_KEY_PATH" "$key_dir/private_keys/AuthKey_${APP_STORE_API_KEY_ID}.p8"

  ipa_path="$(cd "$(dirname "$ipa")" && pwd)/$(basename "$ipa")"
  echo "== upload =="
  ( cd "$key_dir" && xcrun altool --upload-app --type ios \
    --file "$ipa_path" \
    --apiKey "$APP_STORE_API_KEY_ID" --apiIssuer "$APP_STORE_API_ISSUER" )
fi

echo "== done: $ipa =="
