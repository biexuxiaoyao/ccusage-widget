#!/bin/zsh
# make-dmg.sh — package the built Release app into the GitHub Release
# artifact set: drag-install DMG + ditto zip + both .sha256 checksums.
# Requires a prior build (./scripts/build.sh); run ./scripts/install.sh too
# so the build-tree patches (NSExtension plist, bundled scripts, icon) and the
# ad-hoc signature travel in the bundle. This script does NOT re-sign: it
# packages whatever install.sh left behind, as-is.
# Output (all in build/, naming aligned with the GitHub Release assets):
#   CCUsageWidget-<version>-macOS.dmg        (+ .dmg.sha256)
#   CCUsageWidget-<version>-macOS.zip        (+ .zip.sha256)
# Checksum convention: plain `shasum -a 256` output with the BARE filename
# ("<hash>  CCUsageWidget-<version>-macOS.dmg"), so the .sha256 files upload
# verbatim as Release assets and `cd build && shasum -a 256 -c *.sha256`
# passes. (The v1.1.0 release regenerated these by hand; see handoff
# 2026-12-24-dmg-sha-fix.md.)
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
ZIP="build/CCUsageWidget-${VERSION}-macOS.zip"
STAGE="$(mktemp -d)"
cleanup() { rm -rf "$STAGE"; }
trap cleanup EXIT

# Drag-install layout: the app plus an /Applications symlink next to it.
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

rm -f "$OUT" "$OUT.sha256" "$ZIP" "$ZIP.sha256"
hdiutil create -volname "CCUsage Widget" -srcfolder "$STAGE" -ov -format UDZO \
  "$OUT" >>/tmp/ccusage-widget-dmg.log 2>&1 || { tail -20 /tmp/ccusage-widget-dmg.log; exit 1; }

# Release zip asset: ditto -c -k --keepParent on the same install.sh-patched
# bundle, top-level CCUsageWidget.app/ (matches the v1.0.1/v1.1.0 zips).
ditto -c -k --keepParent "$APP" "$ZIP"

# Checksums with bare filenames: cd into build/ so shasum records only the
# file name, making each .sha256 directly usable as a Release asset and
# `shasum -a 256 -c` verifiable from build/.
DMG_NAME="${OUT##*/}"
ZIP_NAME="${ZIP##*/}"
(
  cd build || exit 1
  shasum -a 256 "$DMG_NAME" > "$DMG_NAME.sha256"
  shasum -a 256 "$ZIP_NAME" > "$ZIP_NAME.sha256"
)

echo "release artifacts ok: $OUT (+.sha256) and $ZIP (+.sha256), bare-filename checksums; verify: cd build && shasum -a 256 -c *.sha256 (log: /tmp/ccusage-widget-dmg.log)"
