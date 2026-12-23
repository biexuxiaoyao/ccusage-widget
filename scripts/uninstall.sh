#!/bin/zsh
# uninstall.sh — reverse of install.sh: stop and remove the launchd refresh
# job, delete its plist, remove /Applications/CCUsageWidget.app.
# Read-only w.r.t. the repo; supports --dry-run (print actions, change nothing).
set -eu
cd "$(dirname "$0")/.."

DRY_RUN=0
case "${1:-}" in
  --dry-run) DRY_RUN=1 ;;
  "") ;;
  *) echo "usage: ./scripts/uninstall.sh [--dry-run]" >&2; exit 1 ;;
esac

LABEL="com.xuyao.ccusage-widget.refresh"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
APP="/Applications/CCUsageWidget.app"

run() {
  if (( DRY_RUN )); then
    echo "[dry-run] $*"
  else
    echo "$*"
    eval "$@"
  fi
}

echo "uninstalling CCUsageWidget (launchd job + app bundle)"

# 1) Stop the launchd job (no-op when not loaded).
if launchctl print "gui/$UID/$LABEL" >/dev/null 2>&1; then
  run "launchctl bootout gui/$UID/$LABEL"
else
  echo "launchd job $LABEL not loaded — nothing to bootout"
fi

# 2) Remove the launchd plist.
if [[ -f "$PLIST" ]]; then
  run "rm -f '$PLIST'"
else
  echo "plist not found — nothing to remove: $PLIST"
fi

# 3) Remove the app bundle (list the path first so --dry-run output is auditable).
if [[ -d "$APP" ]]; then
  echo "will remove: $APP"
  run "rm -rf '$APP'"
else
  echo "app not found — nothing to remove: $APP"
fi

if (( DRY_RUN )); then
  echo "dry-run complete (no changes made)"
else
  echo "uninstalled: launchd job, plist, $APP"
fi
