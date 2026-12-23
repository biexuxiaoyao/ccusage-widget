#!/bin/zsh
# Pull ccusage snapshots (today / this week / this month / per-agent / last 7 days)
# and write them atomically to the CCUsageWidget snapshot directory.
# Consumed by the WidgetKit extension (read-only) and the status app.
#
# Output directory selection is sandbox-aware: the launchd job and the status
# app (and the in-widget refresh intent, which runs in the non-sandboxed app
# process) see the real ~/Library/Application Support path, while a sandboxed
# extension process can only write inside its container. We pick the first
# writable candidate and mirror to the other one whenever it is writable.
set -u

export PATH="$HOME/.npm-global/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

CC="${CCUSAGE_BIN:-}"
if [[ -z "$CC" ]]; then
  CC="$(command -v ccusage || true)"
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
trap 'rm -rf "$WORK"' EXIT

fail() { echo "error: $1" >&2; exit 1; }

"$CC" daily --json --last 1                  > "$WORK/daily-last1.json" 2>"$WORK/e1" || fail "ccusage daily --last 1: $(tail -1 "$WORK/e1")"
"$CC" weekly --json --last 1                 > "$WORK/weekly.json"      2>"$WORK/e2" || fail "ccusage weekly --last 1: $(tail -1 "$WORK/e2")"
"$CC" monthly --json --last 1                > "$WORK/monthly.json"     2>"$WORK/e3" || fail "ccusage monthly --last 1: $(tail -1 "$WORK/e3")"
"$CC" monthly --json --by-agent --last 1     > "$WORK/monthly-agent.json" 2>"$WORK/e4" || fail "ccusage monthly --by-agent: $(tail -1 "$WORK/e4")"
"$CC" daily --json --last 7                  > "$WORK/daily7.json"      2>"$WORK/e5" || fail "ccusage daily --last 7: $(tail -1 "$WORK/e5")"
"$CC" daily --json --last 30                 > "$WORK/daily30.json"     2>"$WORK/e6" || fail "ccusage daily --last 30: $(tail -1 "$WORK/e6")"

SCRIPT_DIR="${0:A:h}"
MERGE="$SCRIPT_DIR/merge-usage.js"
[[ -f "$MERGE" ]] || MERGE="$(dirname "$0")/merge-usage.js"
[[ -f "$MERGE" ]] || fail "merge-usage.js not found next to refresh-usage.sh"

node "$MERGE" \
  "$WORK/daily-last1.json" \
  "$WORK/weekly.json" \
  "$WORK/monthly.json" \
  "$WORK/monthly-agent.json" \
  "$WORK/daily7.json" \
  "$WORK/daily30.json" > "$WORK/usage.json" || fail "merge-usage.js failed"

mv "$WORK/usage.json" "$OUT_DIR/usage.json.tmp"
mv "$OUT_DIR/usage.json.tmp" "$OUT_DIR/usage.json"

# Mirror the snapshot to the other directory when writable, so the sandboxed
# widget extension (reads its container mirror) and the non-sandboxed status
# app (reads the real directory) always see a fresh copy.
for M in "$REAL_DIR" "$CONT_DIR"; do
  [[ "$M" == "$OUT_DIR" ]] && continue
  writable_dir "$M" || continue
  cp "$OUT_DIR/usage.json" "$M/usage.json.tmp" && mv "$M/usage.json.tmp" "$M/usage.json"
done

echo "ok $(date +%FT%T%z) dir=$OUT_DIR month=$(node -e "console.log(require('$OUT_DIR/usage.json').month.cost.toFixed(2))" 2>/dev/null)"
