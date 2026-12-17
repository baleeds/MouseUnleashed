#!/usr/bin/env bash
# Builds the app and packages it as build/Mouse-Unleashed-<version>.dmg: a
# window with the app, an arrow and an Applications shortcut to drag onto.
# Uses dmgbuild (in .venv), which writes the window layout without Finder.
set -euo pipefail
cd "$(dirname "$0")/.."

DMGBUILD=".venv/bin/dmgbuild"
if [[ ! -x "$DMGBUILD" ]]; then
  echo "dmgbuild is missing. Install it with:"
  echo "  python3 -m venv .venv && .venv/bin/pip install dmgbuild"
  exit 1
fi

./build.sh
APP="build/Mouse Unleashed.app"
VERSION="$(defaults read "$PWD/$APP/Contents/Info" CFBundleShortVersionString)"
DMG="build/Mouse-Unleashed-$VERSION.dmg"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

swift scripts/make-dmg-background.swift "$WORK/background.png" 1 2>/dev/null
swift scripts/make-dmg-background.swift "$WORK/background@2x.png" 2 2>/dev/null
# Eject copies of an earlier build that are still open; otherwise Finder keeps
# showing the old window and the new image mounts as "Mouse Unleashed 1".
for vol in "/Volumes/Mouse Unleashed"*; do
  [[ -d "$vol" ]] || continue
  hdiutil detach "$vol" -quiet || {
    echo "Could not eject $vol. Close its Finder window and run this again."
    exit 1
  }
done
rm -f "$DMG"
"$DMGBUILD" -s scripts/dmg-settings.py \
  -D app="$APP" -D background="$WORK/background.png" \
  "Mouse Unleashed" "$DMG" >/dev/null

IDENTITY="$(codesign -dvv "$APP" 2>&1 | awk -F= '/^Authority=/ && !found {print $2; found=1}')"
if [[ -n "$IDENTITY" ]]; then
  TIMESTAMP=()
  [[ "${RELEASE:-}" == 1 ]] && TIMESTAMP=(--timestamp)
  codesign --force ${TIMESTAMP[@]+"${TIMESTAMP[@]}"} --sign "$IDENTITY" "$DMG"
fi
echo "Built $DMG"
