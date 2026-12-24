#!/bin/zsh
# make-dmg.sh — package the built Release app into a drag-install DMG.
# Requires a prior build (./scripts/build.sh); run ./scripts/install.sh too
# so the build-tree patches (NSExtension plist, bundled scripts, icon) and the
# ad-hoc signature travel in the bundle. This script does NOT re-sign: it
# packages whatever install.sh left behind, as-is.
# Output: build/CCUsageWidget-<version>-macOS.dmg (+ matching .sha256),
# naming aligned with the GitHub Release zip assets
# (CCUsageWidget-<version>-macOS.zip / .zip.sha256).
# Version source: CFBundleShortVersionString in the app's Info.plist.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Build/Products/Release/CCUsageWidget.app"
if [[ ! -d "$APP" ]]; then
  echo "error: $APP not found — run ./scripts/build.sh first" >&2
  exit 1
fi

PLIST="$APP/Contents/Info.plist"
VERSION="$(plutil -extract CFBundleShortVersionString raw "$PLIST" 2>/dev/null)" || {
  echo "error: CFBundleShortVersionString missing from $PLIST — set MARKETING_VERSION in project.yml, then rerun ./scripts/build.sh" >&2
  exit 1
}
if [[ -z "$VERSION" ]]; then
  echo "error: empty CFBundleShortVersionString in $PLIST" >&2
  exit 1
fi

OUT="build/CCUsageWidget-${VERSION}-macOS.dmg"
STAGE="$(mktemp -d)"
cleanup() { rm -rf "$STAGE"; }
trap cleanup EXIT

# Drag-install layout: the app plus an /Applications symlink next to it.
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

rm -f "$OUT" "$OUT.sha256"
hdiutil create -volname "CCUsage Widget" -srcfolder "$STAGE" -ov -format UDZO \
  "$OUT" >>/tmp/ccusage-widget-dmg.log 2>&1 || { tail -20 /tmp/ccusage-widget-dmg.log; exit 1; }

# Same checksum convention as the release zip assets: plain shasum -a 256
# output ("<hash>  <filename>") written next to the DMG.
shasum -a 256 "$OUT" > "$OUT.sha256"

echo "dmg ok: $OUT + $OUT.sha256 (log: /tmp/ccusage-widget-dmg.log)"