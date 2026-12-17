#!/usr/bin/env bash
# Builds build/Mouse Unleashed.app, signed as chosen by scripts/signing.sh
# (Developer ID for TEAM_ID in signing.local.sh if available). A certificate
# keeps Accessibility access across rebuilds; ad-hoc does not.
# Set RELEASE=1 to add the secure timestamp that notarization requires.
set -euo pipefail
cd "$(dirname "$0")"

SDK="$(xcrun --show-sdk-path)"
APP="build/Mouse Unleashed.app"
source scripts/signing.sh
IDENTITY="$(signing_identity)"
echo "Signing with: $IDENTITY"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

for ARCH in arm64 x86_64; do
  xcrun swiftc -O -swift-version 5 \
    -target "$ARCH-apple-macos13.0" -sdk "$SDK" \
    -import-objc-header Sources/Bridge.h \
    -F "$SDK/System/Library/PrivateFrameworks" \
    -framework MultitouchSupport -framework ApplicationServices \
    -framework AppKit -framework ServiceManagement \
    Sources/*.swift -o "build/MouseUnleashed-$ARCH"
done
lipo -create build/MouseUnleashed-arm64 build/MouseUnleashed-x86_64 \
  -output "$APP/Contents/MacOS/MouseUnleashed"
rm build/MouseUnleashed-arm64 build/MouseUnleashed-x86_64

# Notarization needs a secure timestamp (fetched from Apple, so release only).
TIMESTAMP=()
[[ "${RELEASE:-}" == 1 ]] && TIMESTAMP=(--timestamp)
codesign --force --options runtime ${TIMESTAMP[@]+"${TIMESTAMP[@]}"} --sign "$IDENTITY" "$APP"
echo "Built $APP"

# ./build.sh install: replace /Applications/Mouse Unleashed.app and start it.
if [[ "${1:-}" == "install" ]]; then
  # Quit the running copy (also under its pre-1.0 bundle ID).
  for id in com.leeds.MouseUnleashed local.mouseunleashed; do
    osascript -e "tell application id \"$id\" to quit" 2>/dev/null || true
  done
  sleep 1
  # Replace the bundle's contents rather than the bundle: macOS may protect
  # the installed folder itself (com.apple.macl) from deletion by scripts.
  DEST="/Applications/Mouse Unleashed.app"
  mkdir -p "$DEST"
  rm -rf "$DEST/Contents"
  ditto "$APP" "$DEST"
  open "/Applications/Mouse Unleashed.app"
  echo "Installed to /Applications/Mouse Unleashed.app"
fi
