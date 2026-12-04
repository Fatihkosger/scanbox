#!/bin/bash
# Builds a Release Scanbox.app (ad-hoc signed) and packages it into a drag-to-install DMG.
# Usage: scripts/build-dmg.sh
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(awk '/MARKETING_VERSION:/ {print $2; exit}' project.yml)
APP=build/DerivedData/Build/Products/Release/Scanbox.app
STAGE=build/dmg
DMG=build/Scanbox-$VERSION.dmg

command -v xcodegen >/dev/null || { echo "xcodegen not found: brew install xcodegen"; exit 1; }

xcodegen generate
xcodebuild -project Scanbox.xcodeproj -scheme Scanbox -configuration Release \
  -derivedDataPath build/DerivedData CODE_SIGN_IDENTITY=- build | grep -E "error:|BUILD" || true
[ -d "$APP" ] || { echo "Build failed"; exit 1; }

# Ad-hoc signature (no Apple Developer ID).
codesign --force --deep --sign - "$APP"
codesign --verify --strict --verbose=1 "$APP"

rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Scanbox $VERSION" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"

echo "Created $DMG ($(du -h "$DMG" | cut -f1))"
