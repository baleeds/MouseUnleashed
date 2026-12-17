#!/usr/bin/env bash
# Builds the public download, build/Mouse-Unleashed.dmg: signed with a
# Developer ID certificate, notarized by Apple and stapled, so it opens on any
# Mac without warnings. Upload it to a GitHub release under exactly that name;
# the website links to releases/latest/download/Mouse-Unleashed.dmg.
#
# One-time setup:
#   1. signing.local.sh with your TEAM_ID (copy signing.example.sh).
#   2. A "Developer ID Application" certificate for that team in your keychain.
#   3. Notarization credentials, saved in the keychain under NOTARY_PROFILE:
#        xcrun notarytool store-credentials mouse-unleashed \
#          --apple-id <Apple ID of the developer account> --team-id <TEAM_ID>
#      It asks for an app-specific password (create one at account.apple.com).
set -euo pipefail
cd "$(dirname "$0")/.."

source scripts/signing.sh
IDENTITY="${CODESIGN_IDENTITY:-$(developer_id_identity)}"
if [[ "$IDENTITY" != "Developer ID Application"* ]]; then
  echo "No Developer ID Application certificate${TEAM_ID:+ for team $TEAM_ID} in the keychain." >&2
  exit 1
fi
PROFILE="$NOTARY_PROFILE"

RELEASE=1 CODESIGN_IDENTITY="$IDENTITY" scripts/make-dmg.sh
VERSION="$(defaults read "$PWD/build/Mouse Unleashed.app/Contents/Info" CFBundleShortVersionString)"
DMG="build/Mouse-Unleashed.dmg"
cp "build/Mouse-Unleashed-$VERSION.dmg" "$DMG"

echo "Submitting to Apple for notarization (usually a few minutes)..."
xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature --verbose "$DMG"

echo
echo "Ready: $DMG (version $VERSION)"
echo "Upload it to a GitHub release tagged v$VERSION, named exactly Mouse-Unleashed.dmg."
