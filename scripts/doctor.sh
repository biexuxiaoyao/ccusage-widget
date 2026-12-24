#!/bin/zsh
# doctor.sh — environment diagnostics. READ-ONLY: changes nothing.
# Checks toolchain, data pipeline health and reports OK/WARN/FAIL per item
# with a fix suggestion. Exit code: 0 when no FAIL, 1 when any FAIL.
set -u
cd "$(dirname "$0")/.."

source "$(dirname "$0")/env.sh"
: "${CCUSAGE_ENV_PATH:=}" "${CCUSAGE_NODE_BIN:=}" "${CCUSAGE_CCUSAGE_BIN:=}"

FAILS=0
warn() { print -r -- "[WARN] $1"; print -r -- "       fix: $2"; }
fail() { print -r -- "[FAIL] $1"; print -r -- "       fix: $2"; FAILS=$(( FAILS + 1 )); }
ok()   { print -r -- "[OK]   $1"; }

REAL_DIR="$HOME/Library/Application Support/CCUsageWidget"
CONT_DIR="$HOME/Library/Containers/com.xuyao.ccusage-widget.widget/Data/Library/Application Support/CCUsageWidget"
LABEL="com.xuyao.ccusage-widget.refresh"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
USAGE="$REAL_DIR/usage.json"

print "=== CCUsageWidget doctor ==="
print ""
print -r -- "--- system ---"

# --- macOS version (WidgetKit interactivity in this app needs 14+) ---
OS_VER="$(sw_vers -productVersion 2>/dev/null || echo '')"
OS_MAJOR="${OS_VER%%.*}"
if [[ -z "$OS_VER" ]]; then
  fail "macOS version unknown (sw_vers failed)" "run on macOS"
elif (( OS_MAJOR >= 14 )); then
  ok "macOS $OS_VER"
else
  warn "macOS $OS_VER (app targets macOS 14+ features)" "upgrade to macOS 14 or newer"
fi

# --- CPU architecture ---
ok "arch: $(uname -m)"

# --- Xcode / xcodegen ---
if command -v xcodebuild >/dev/null 2>&1; then
  ok "xcodebuild: $(xcodebuild -version 2>/dev/null | head -1)"
else
  fail "xcodebuild not found" "install Xcode (xcode-select --install or App Store)"
fi
if command -v xcodegen >/dev/null 2>&1; then
  ok "xcodegen: $(command -v xcodegen)"
else
  fail "xcodegen not found" "brew install xcodegen"
fi
print ""
print -r -- "--- node / ccusage ---"

# --- node (probe PATH + nvm/fnm/volta/mise/bun via env.sh) ---
if [[ -n "$CCUSAGE_NODE_BIN" ]]; then
  NODE_VER="$("$CCUSAGE_NODE_BIN" --version 2>/dev/null || echo '?')"
  ok "node: $CCUSAGE_NODE_BIN ($NODE_VER)"
else
  fail "node not found (PATH + nvm/fnm/volta/mise/bun probes all empty)" "install node, or set PATH; see scripts/env.sh"
fi

# --- ccusage ---
if [[ -n "$CCUSAGE_CCUSAGE_BIN" ]]; then
  CC_VER="$("$CCUSAGE_CCUSAGE_BIN" --version 2>/dev/null | head -1 || echo '?')"
  ok "ccusage: $CCUSAGE_CCUSAGE_BIN ($CC_VER)"
else
  fail "ccusage not found" "npm install -g ccusage (or set CCUSAGE_BIN)"
fi

# --- ccusage smoke test ---
if [[ -n "$CCUSAGE_CCUSAGE_BIN" ]]; then
  SMOKE_OUT="$("$CCUSAGE_CCUSAGE_BIN" daily --json --last 1 2>/tmp/ccusage-widget-doctor-smoke.err)"
  if [[ $? -eq 0 && "$SMOKE_OUT" == \{* ]]; then
    ok "ccusage smoke test: daily --json --last 1 returned JSON"
  else
    fail "ccusage daily --json --last 1 failed: $(tail -1 /tmp/ccusage-widget-doctor-smoke.err 2>/dev/null)" "check ccusage install / claude credentials"
  fi
fi
print ""
print -r -- "--- launchd refresh job ---"

if launchctl print "gui/$UID/$LABEL" >/dev/null 2>&1; then
  ok "launchd job $LABEL loaded (launchctl print succeeded)"
elif [[ -f "$PLIST" ]]; then
  warn "plist present but job not loaded: $PLIST" "./scripts/install.sh (or launchctl bootstrap gui/$UID $PLIST)"
else
  warn "no launchd job installed ($PLIST missing)" "./scripts/install.sh or ./scripts/package.sh"
fi

# --- refresh interval consistency (settings.json vs plist StartInterval) ---
# settings.json's refreshIntervalMinutes (missing → default 600) must match
# the plist's StartInterval (seconds). WARN, not FAIL: the user may have
# hand-edited the plist on purpose, and the app rewrites the plist from
# settings.json on the next interval change anyway.
if [[ -f "$PLIST" ]]; then
  SETTINGS_JSON="$REAL_DIR/settings.json"
  [[ -f "$SETTINGS_JSON" ]] || SETTINGS_JSON="$CONT_DIR/settings.json"
  IV_MIN=600
  if [[ -f "$SETTINGS_JSON" ]]; then
    IV_RAW="$(sed -n 's/.*"refreshIntervalMinutes": *\([0-9][0-9]*\).*/\1/p' "$SETTINGS_JSON" | head -1)"
    [[ -n "$IV_RAW" ]] && IV_MIN="$IV_RAW"
  fi
  PLIST_IV="$(plutil -extract StartInterval raw "$PLIST" 2>/dev/null || echo '')"
  if [[ -z "$PLIST_IV" ]]; then
    warn "plist has no readable StartInterval: $PLIST" "re-run ./scripts/install.sh"
  elif (( PLIST_IV != IV_MIN * 60 )); then
    warn "refresh interval mismatch: settings.json wants ${IV_MIN}m, plist StartInterval is ${PLIST_IV}s" \
         "change the interval in the status window (rewrites plist + reloads launchd), or set settings.json to match"
  else
    ok "refresh interval consistent: ${IV_MIN}m (plist StartInterval ${PLIST_IV}s)"
  fi
fi
print ""
print -r -- "--- data files ---"

age_seconds() {
  local m
  m="$(stat -f %m "$1" 2>/dev/null)" || { echo -1; return; }
  echo $(( $(date +%s) - m ))
}

for D in "$REAL_DIR" "$CONT_DIR"; do
  F="$D/usage.json"
  NAME="${D/$HOME/~}"
  if [[ ! -f "$F" ]]; then
    warn "usage.json missing: $NAME" "wait for the next refresh or run /Applications/CCUsageWidget.app/Contents/Resources/refresh-usage.sh"
  elif [[ ! -r "$F" ]]; then
    fail "usage.json not readable: $NAME" "check file permissions (chmod u+rw)"
  else
      AGE="$(age_seconds "$F")"
      if (( AGE >= 0 && AGE <= 5400 )); then
        ok "usage.json readable: $NAME (age ${AGE}s)"
      else
        warn "usage.json stale: $NAME (age ${AGE}s, threshold 5400s)" "check refresh-state.json below and the ccusage smoke test above"
      fi
  fi
done

# --- refresh-state.json summary ---
STATE=""
for D in "$REAL_DIR" "$CONT_DIR"; do
  [[ -f "$D/refresh-state.json" ]] && { STATE="$D/refresh-state.json"; break; }
done
if [[ -n "$STATE" ]]; then
  LA="$(sed -n 's/.*"lastAttemptAt": *"\([^"]*\)".*/\1/p' "$STATE" | head -1)"
  LS="$(sed -n 's/.*"lastSuccessAt": *"\([^"]*\)".*/\1/p' "$STATE" | head -1)"
  LE="$(sed -n 's/.*"lastError": *"\([^"]*\)".*/\1/p' "$STATE" | head -1)"
  print -r -- "[INFO] refresh-state (${STATE/$HOME/~}):"
  print -r -- "       lastAttemptAt=${LA:-?} lastSuccessAt=${LS:-?} lastError=${LE:-null}"
  if [[ "$LE" != "null" && -n "$LE" ]]; then
    warn "last refresh recorded an error: $LE" "reproduce with the bundled refresh-usage.sh and read its stderr"
  fi
else
  warn "refresh-state.json not found" "it appears after the first refresh attempt"
fi
print ""
print -r -- "--- summary ---"
if (( FAILS > 0 )); then
  print "FAIL: $FAILS item(s) failed"
  exit 1
fi
print "PASS: no failures (WARNs above are advisory)"
exit 0
