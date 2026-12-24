#!/bin/zsh
# Pull ccusage snapshots and write them atomically to the CCUsageWidget
# snapshot directory. Consumed by the WidgetKit extension (read-only) and
# the status app.
#
# Phase 4b: two CLI calls instead of six. `daily --last 91` (91 days so the
# detail window's 90-day range selector is fully covered, and a 31-day month
# is still fully covered on its last day) carries today / this week / this
# month / last 7 days / the daily chart series (7/30/90-day windows), all
# derived by merge-usage.js --derive-from-daily30 (week = local Monday
# 00:00, month = local 1st; both verified equal to the dedicated
# weekly/monthly CLI output).
# `monthly --by-agent --last 1` stays a separate call (per-agent breakdowns
# are not derivable from the daily export's period rows).
#
# Output directory selection is sandbox-aware: the launchd job and the status
# app (and the in-widget refresh intent, which runs in the non-sandboxed app
# process) see the real ~/Library/Application Support path, while a sandboxed
# extension process can only write inside its container. We pick the first
# writable candidate and mirror to the other one whenever it is writable.
set -u

# Shared environment probe (scripts/env.sh, shipped next to this script in the
# app bundle): prepends node-manager bin dirs (nvm/fnm/volta/mise/bun/npm-global)
# to the historical default PATH. When nothing extra is found, CCUSAGE_ENV_PATH
# equals the old hardcoded PATH byte-for-byte, so behaviour is unchanged.
# Falls back to the legacy hardcoded PATH if env.sh is missing (stale bundle).
ENV_SH="${0:A:h}/env.sh"
if [[ -f "$ENV_SH" ]]; then
  source "$ENV_SH"
  export PATH="$CCUSAGE_ENV_PATH"
else
  export PATH="$HOME/.npm-global/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
fi

CC="${CCUSAGE_BIN:-}"
if [[ -z "$CC" ]]; then
  CC="${CCUSAGE_CCUSAGE_BIN:-$(command -v ccusage || true)}"
fi
if [[ -z "$CC" ]]; then
  echo "error: ccusage not found on PATH (set CCUSAGE_BIN)" >&2
  exit 1
fi

REAL_DIR="$HOME/Library/Application Support/CCUsageWidget"
CONT_DIR="$HOME/Library/Containers/com.xuyao.ccusage-widget.widget/Data/Library/Application Support/CCUsageWidget"

writable_dir() {
  mkdir -p "$1" 2>/dev/null || return 1
  [[ -w "$1" ]]
}

OUT_DIR=""
for d in "$REAL_DIR" "$CONT_DIR"; do
  if writable_dir "$d"; then OUT_DIR="$d"; break; fi
done
[[ -n "$OUT_DIR" ]] || { echo "error: no writable output directory" >&2; exit 1; }

mkdir -p "$HOME/Library/Logs"
WORK="$(mktemp -d "$OUT_DIR/work.XXXXXX")"
TMP=""
LOCK_HELD=0

fail() { echo "error: $1" >&2; exit 1; }

# --- cross-process mutual exclusion --------------------------------------
# launchd (every 600s), the status app's Refresh button and the in-widget
# refresh intent can all trigger this script concurrently. A non-blocking
# `mkdir` lock serializes them; waiters retry once per second for up to
# ~240s before giving up. The lock dir holds the owner pid for diagnosis.
# A holder killed before its EXIT trap ran (SIGKILL, app replacement
# mid-refresh) leaks the lock: waiters reclaim it once the owner pid is
# dead, or once a pid-less lock has been waited on past 60s. The EXIT
# trap is installed before the lock loop so a lock-timeout exit also
# removes this run's WORK directory (previously leaked one per cycle).
cleanup() {
  rm -rf "$WORK"
  [[ -n "$TMP" && -e "$TMP" ]] && rm -f "$TMP"
  if (( LOCK_HELD )) && [[ "$(cat "$LOCK_DIR/pid" 2>/dev/null)" == "$$" ]]; then
    rm -rf "$LOCK_DIR"
  fi
}
LOCK_DIR="$OUT_DIR/.refresh.lock"
trap cleanup EXIT

LOCK_WAITED=0
while ! mkdir "$LOCK_DIR" 2>/dev/null; do
  holder="$(cat "$LOCK_DIR/pid" 2>/dev/null || true)"
  if [[ -n "$holder" ]] && ! kill -0 "$holder" 2>/dev/null; then
    echo "warning: reclaiming stale lock from dead pid $holder" >&2
    rm -rf "$LOCK_DIR"
    continue
  fi
  if [[ -z "$holder" ]] && (( LOCK_WAITED >= 60 )); then
    echo "warning: reclaiming stale lock without pid file (waited ${LOCK_WAITED}s)" >&2
    rm -rf "$LOCK_DIR"
    continue
  fi
  if (( LOCK_WAITED >= 240 )); then
    echo "error: another refresh in progress (lock held by pid ${holder:-?}, waited ${LOCK_WAITED}s)" >&2
    exit 1
  fi
  sleep 1
  LOCK_WAITED=$(( LOCK_WAITED + 1 ))
done
echo $$ > "$LOCK_DIR/pid"
LOCK_HELD=1

# --- refresh state sidecar ------------------------------------------------
# refresh-state.json records freshness for the widget/app UI: when a refresh
# was attempted, when it last succeeded, and why the last attempt failed.
# Atomic write (mktemp + mv), same pattern as usage.json; every publish also
# mirrors to the other directory whenever it is writable. attempt=now is
# written right after the lock is taken (preserving the previous
# success/error); on success success=now and error=null; every in-lock fail
# path records the failure reason (fail() is redefined below once
# publish_state exists).
STATE_NAME="refresh-state.json"
STATE_FILE="$OUT_DIR/$STATE_NAME"
ATTEMPT_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
OLD_SUCCESS=""
OLD_ERROR=""
if [[ -f "$STATE_FILE" ]]; then
  OLD_SUCCESS="$(sed -n 's/.*"lastSuccessAt": *"\([^"]*\)".*/\1/p' "$STATE_FILE" | head -1)"
  OLD_ERROR="$(sed -n 's/.*"lastError": *"\([^"]*\)".*/\1/p' "$STATE_FILE" | head -1)"
fi

json_str() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  print -r -- "\"$s\""
}

publish_state() {
  # $1: lastSuccessAt ("" => null), $2: lastError ("" => null)
  local s e stmp m mtmp
  s="null"; [[ -n "$1" ]] && s="$(json_str "$1")"
  e="null"; [[ -n "$2" ]] && e="$(json_str "$2")"
  stmp="$(mktemp "$OUT_DIR/refresh-state.json.XXXXXX")" || return 1
  print -r -- "{\"lastAttemptAt\": \"$ATTEMPT_AT\", \"lastSuccessAt\": $s, \"lastError\": $e}" > "$stmp" \
    || { rm -f "$stmp"; return 1; }
  mv "$stmp" "$STATE_FILE" || { rm -f "$stmp"; return 1; }
  for m in "$REAL_DIR" "$CONT_DIR"; do
    [[ "$m" == "$OUT_DIR" ]] && continue
    writable_dir "$m" || continue
    mtmp="$(mktemp "$m/refresh-state.json.XXXXXX")"
    if [[ -n "$mtmp" ]] && cp "$STATE_FILE" "$mtmp" 2>/dev/null && mv "$mtmp" "$m/$STATE_NAME" 2>/dev/null; then
      :
    else
      [[ -n "$mtmp" && -e "$mtmp" ]] && rm -f "$mtmp"
      echo "warning: mirror $STATE_NAME write to $m failed (degraded)" >&2
    fi
  done
  return 0
}

# In-lock failures record the reason in the sidecar before exiting.
fail() {
  echo "error: ${1:0:200}" >&2
  publish_state "$OLD_SUCCESS" "${1:0:200}" || true
  exit 1
}

# attempt=now, previous success/error preserved.
publish_state "$OLD_SUCCESS" "$OLD_ERROR" || true

"$CC" daily --json --last 91                 > "$WORK/daily-range.json" 2>"$WORK/e1" || fail "ccusage daily --last 91: $(tail -1 "$WORK/e1")"
"$CC" monthly --json --by-agent --last 1     > "$WORK/monthly-agent.json" 2>"$WORK/e2" || fail "ccusage monthly --by-agent: $(tail -1 "$WORK/e2")"

SCRIPT_DIR="${0:A:h}"
MERGE="$SCRIPT_DIR/merge-usage.js"
[[ -f "$MERGE" ]] || MERGE="$(dirname "$0")/merge-usage.js"
[[ -f "$MERGE" ]] || fail "merge-usage.js not found next to refresh-usage.sh"

node "$MERGE" --derive-from-daily30 \
  "$WORK/daily-range.json" \
  "$WORK/monthly-agent.json" > "$WORK/usage.json" || fail "merge-usage.js failed"

# --- primary write: unique temp name, non-empty check, atomic rename -----
# mktemp gives each concurrent (or stale) run its own temp file, so no run
# can clobber another's in-flight snapshot. The rename publishes it.
TMP="$(mktemp "$OUT_DIR/usage.json.XXXXXX")" || fail "mktemp in $OUT_DIR failed"
cp "$WORK/usage.json" "$TMP" || fail "copy merged snapshot to $TMP failed"
[[ -s "$TMP" ]] || fail "merged snapshot is empty, refusing to publish"
mv "$TMP" "$OUT_DIR/usage.json" || fail "publishing $TMP -> $OUT_DIR/usage.json failed"
TMP=""

# Success: record success=now and clear the recorded error.
publish_state "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "" || true

# Mirror the snapshot to the other directory when writable, so the sandboxed
# widget extension (reads its container mirror) and the non-sandboxed status
# app (reads the real directory) always see a fresh copy.
# Mirror failures degrade (mirror=degraded on the ok line) instead of
# failing the whole refresh: the primary directory is authoritative.
MIRROR_STATUS=""
for M in "$REAL_DIR" "$CONT_DIR"; do
  [[ "$M" == "$OUT_DIR" ]] && continue
  writable_dir "$M" || continue
  MTMP="$(mktemp "$M/usage.json.XXXXXX")"
  if [[ -z "$MTMP" ]] || ! cp "$OUT_DIR/usage.json" "$MTMP" 2>/dev/null || ! mv "$MTMP" "$M/usage.json" 2>/dev/null; then
    echo "warning: mirror write to $M failed (degraded)" >&2
    MIRROR_STATUS="degraded"
    [[ -n "$MTMP" && -e "$MTMP" ]] && rm -f "$MTMP"
  fi
done

# The ok line is printed only after the primary write succeeded (fail()
# exits otherwise). month=? when the snapshot cannot be re-read.
MONTH="$(node -e "console.log(require('$OUT_DIR/usage.json').month.cost.toFixed(2))" 2>/dev/null)" || MONTH=""
echo "ok $(date +%FT%T%z) dir=$OUT_DIR month=${MONTH:-?}${MIRROR_STATUS:+ mirror=$MIRROR_STATUS}"
