#!/bin/zsh
# test.sh — automated tests:
#   1) Swift unit tests via xcodebuild test (Tests/CCUsageCoreTests)
#   2) Node contract tests via `node --test scripts/*.test.js`
# Writes only to build/ and the log below; touches no system state.
# Log: /tmp/ccusage-widget-test.log
set -eu
cd "$(dirname "$0")/.."

LOG=/tmp/ccusage-widget-test.log

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "error: xcodegen not found (brew install xcodegen)" >&2
  exit 1
fi
if ! command -v node >/dev/null 2>&1; then
  echo "error: node not found (required for merge-usage.js contract tests)" >&2
  exit 1
fi

xcodegen generate >>"$LOG" 2>&1 || { tail -20 "$LOG"; exit 1; }

echo "== swift tests (Tests/CCUsageCoreTests) =="
xcodebuild test -project CCUsageWidget.xcodeproj -scheme CCUsageWidgetApp \
  -destination 'platform=macOS,arch=arm64' \
  CODE_SIGN_IDENTITY="-" DEVELOPMENT_TEAM="" \
  >>"$LOG" 2>&1 || { tail -30 "$LOG"; exit 1; }
grep -E "Test Suite|Executed .* tests" "$LOG" | tail -8

echo "== node tests (scripts/*.test.js) =="
if ls scripts/*.test.js >/dev/null 2>&1; then
  node --test scripts/*.test.js || exit 1
else
  echo "(no node test files found — skipped)"
fi

echo "all tests passed (log: $LOG)"
