#!/bin/zsh
# build.sh — pure build: xcodegen generate + xcodebuild into build/.
# No install, no signing-side system actions, no launchd. Safe for
# contributors who only want to verify the code compiles and passes tests.
# Log: /tmp/ccusage-widget-build.log (same file the legacy package.sh used).
set -eu
cd "$(dirname "$0")/.."

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "error: xcodegen not found (brew install xcodegen)" >&2
  exit 1
fi

xcodegen generate >/tmp/ccusage-widget-build.log 2>&1 || { tail -20 /tmp/ccusage-widget-build.log; exit 1; }
xcodebuild -project CCUsageWidget.xcodeproj -scheme CCUsageWidgetApp \
  -configuration Release -derivedDataPath build build \
  CODE_SIGN_IDENTITY="-" DEVELOPMENT_TEAM="" >>/tmp/ccusage-widget-build.log 2>&1 \
  || { tail -30 /tmp/ccusage-widget-build.log; exit 1; }

echo "build ok: build/Build/Products/Release/CCUsageWidget.app (log: /tmp/ccusage-widget-build.log)"
