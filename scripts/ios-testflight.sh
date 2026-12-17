#!/usr/bin/env bash
# Archive FramerMobile (Release) and upload it to App Store Connect / TestFlight.
#
# Run from Terminal.app (an interactive login session): Xcode's account
# credentials are not readable from background sessions, where xcodebuild
# reports "No Accounts".
#
# Optional App Store Connect API key (no Xcode sign-in needed):
#   ASC_KEY_PATH=~/.appstoreconnect/private_keys/AuthKey_XXXX.p8 \
#   ASC_KEY_ID=XXXX ASC_ISSUER_ID=xxxxxxxx-... scripts/ios-testflight.sh
#
# Bump CURRENT_PROJECT_VERSION in project.yml (then `xcodegen generate`)
# before every upload after the first: build numbers must increase.
set -euo pipefail
cd "$(dirname "$0")/.."

auth=()
if [[ -n "${ASC_KEY_PATH:-}${ASC_KEY_ID:-}${ASC_ISSUER_ID:-}" ]]; then
  : "${ASC_KEY_PATH:?set ASC_KEY_PATH}" "${ASC_KEY_ID:?set ASC_KEY_ID}" "${ASC_ISSUER_ID:?set ASC_ISSUER_ID}"
  auth=(-authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
fi

# Texture overlays are Git LFS objects; without them they ship as pointer files.
git lfs pull

stamp="$(date '+%Y-%m-%d %H.%M')"
archive="$HOME/Library/Developer/Xcode/Archives/$(date +%Y-%m-%d)/FramerMobile $stamp.xcarchive"
export_dir="$(mktemp -d)/FramerMobile-export"

xcodebuild archive \
  -project Framer.xcodeproj -scheme FramerMobile -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$archive" \
  -allowProvisioningUpdates ${auth[@]+"${auth[@]}"}

xcodebuild -exportArchive \
  -archivePath "$archive" \
  -exportOptionsPlist assets/ios/ExportOptions-AppStore.plist \
  -exportPath "$export_dir" \
  -allowProvisioningUpdates ${auth[@]+"${auth[@]}"}

version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$archive/Products/Applications/FramerMobile.app/Info.plist")"
build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$archive/Products/Applications/FramerMobile.app/Info.plist")"
echo
echo "Uploaded Framer $version ($build). Archive: $archive"
echo "It appears in App Store Connect → TestFlight after processing (usually 5–30 min)."
